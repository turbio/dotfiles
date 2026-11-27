let
  ds = {
    type = "grafana-clickhouse-datasource";
    uid = "akvorado";
  };

  # flows that cross the wan, external side of the exporter on one end only
  wan = "xor(InIfBoundary = 'external', OutIfBoundary = 'external')";
  bytes = "Bytes * SamplingRate";

  panel =
    type: title: gridPos: sql: extra:
    {
      inherit type title gridPos;
      datasource = ds;
      targets = [
        {
          refId = "A";
          datasource = ds;
          editorType = "sql";
          # 0 timeseries, 1 table
          format = if type == "timeseries" then 0 else 1;
          queryType = if type == "timeseries" then "timeseries" else "table";
          rawSql = sql;
        }
      ];
    }
    // extra;

  rate =
    title: gridPos: sql:
    panel "timeseries" title gridPos sql {
      # rollups are at least 1m, finer buckets just alternate empty/full
      interval = "1m";
      fieldConfig.defaults = {
        unit = "bps";
        custom = {
          fillOpacity = 15;
          stacking.mode = "normal";
        };
      };
      options.legend = {
        displayMode = "table";
        placement = "right";
        calcs = [
          "mean"
          "max"
        ];
      };
    };

  table =
    title: gridPos: sql:
    panel "table" title gridPos sql {
      fieldConfig.defaults.unit = "decbytes";
    };

  # top 10 of `col`, everything else lumped into "other"
  topRate = col: ''
    SELECT
      $__timeInterval(TimeReceived) AS time,
      if(${col} IN (
        SELECT ${col} FROM $tbl
        WHERE $__timeFilter(TimeReceived)
        GROUP BY ${col}
        ORDER BY sum(${bytes}) DESC
        LIMIT 10
      ), ${col}, 'other') AS name,
      sum(${bytes}) * 8 / $__interval_s AS bps
    FROM $tbl
    WHERE $__timeFilter(TimeReceived)
    GROUP BY time, name
    ORDER BY time
  '';
in
{
  title = "Akvorado Flows";
  uid = "akvorado-flows";
  editable = false;
  time = {
    from = "now-6h";
    to = "now";
  };
  refresh = "1m";

  templating.list = [
    {
      name = "tbl";
      label = "table";
      type = "custom";
      description = "1m keeps ~7d, 5m ~90d, 1h longer";
      query = "flows_1m0s,flows_5m0s,flows_1h0m0s";
      current = {
        text = "flows_1m0s";
        value = "flows_1m0s";
      };
    }
  ];

  panels = [
    (rate "wan in/out"
      {
        x = 0;
        y = 0;
        w = 24;
        h = 9;
      }
      ''
        SELECT
          $__timeInterval(TimeReceived) AS time,
          if(InIfBoundary = 'external', 'in', 'out') AS dir,
          sum(${bytes}) * 8 / $__interval_s AS bps
        FROM $tbl
        WHERE $__timeFilter(TimeReceived) AND ${wan}
        GROUP BY time, dir
        ORDER BY time
      ''
    )
    (rate "top sources" {
      x = 0;
      y = 9;
      w = 12;
      h = 10;
    } (topRate "SrcNetName"))
    (rate "top destinations" {
      x = 12;
      y = 9;
      w = 12;
      h = 10;
    } (topRate "DstNetName"))
    (table "remote asns"
      {
        x = 0;
        y = 19;
        w = 12;
        h = 12;
      }
      ''
        SELECT
          if(InIfBoundary = 'external', SrcAS, DstAS) AS asn,
          dictGetOrDefault('asns', 'name', asn, ''') AS as_name,
          sumIf(${bytes}, InIfBoundary = 'external') AS bytes_in,
          sumIf(${bytes}, OutIfBoundary = 'external') AS bytes_out
        FROM $tbl
        WHERE $__timeFilter(TimeReceived) AND ${wan}
        GROUP BY asn
        ORDER BY bytes_in + bytes_out DESC
        LIMIT 25
      ''
    )
    (table "remote countries"
      {
        x = 12;
        y = 19;
        w = 6;
        h = 12;
      }
      ''
        SELECT
          if(InIfBoundary = 'external', SrcCountry, DstCountry) AS country,
          sumIf(${bytes}, InIfBoundary = 'external') AS bytes_in,
          sumIf(${bytes}, OutIfBoundary = 'external') AS bytes_out
        FROM $tbl
        WHERE $__timeFilter(TimeReceived) AND ${wan}
        GROUP BY country
        ORDER BY bytes_in + bytes_out DESC
        LIMIT 25
      ''
    )
    (table "protocols"
      {
        x = 18;
        y = 19;
        w = 6;
        h = 12;
      }
      ''
        SELECT
          dictGetOrDefault('protocols', 'name', Proto, toString(Proto)) AS proto,
          sum(${bytes}) AS bytes
        FROM $tbl
        WHERE $__timeFilter(TimeReceived)
        GROUP BY proto
        ORDER BY bytes DESC
      ''
    )
  ];
}
