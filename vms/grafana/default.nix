{
  pkgs,
  inventory,
  ...
}:
{
  services.grafana = {
    enable = true;

    # don't care tbh
    settings.security.secret_key = "SW2YcwTIb9zpOOhoPsMm";

    declarativePlugins = with pkgs.grafanaPlugins; [
      prometheus
      loki
      grafana-lokiexplore-app
      grafana-clickhouse-datasource
    ];

    settings.server = {
      http_addr = "0.0.0.0";
      http_port = 3000;
      root_url = "https://graf.turb.io/";
      domain = "graf.turb.io";
    };

    provision.datasources.settings.datasources = [
      {
        name = "Loki";
        type = "loki";
        uid = "loki";
        url = "http://${inventory.vms.loki.addr.ip4}:3100";
        isDefault = false;
      }
      {
        name = "Prometheus";
        type = "prometheus";
        uid = "prometheus";
        url = "http://${inventory.vms.prometheus.addr.ip4}:9090";
        isDefault = true;
      }
      {
        name = "Akvorado";
        type = "grafana-clickhouse-datasource";
        uid = "akvorado";
        jsonData = {
          host = inventory.vms.akvorado.addr.ip4;
          port = 9000;
          protocol = "native";
          username = "grafana";
          defaultDatabase = "default";
        };
      }
    ];

    provision.dashboards.settings.providers = [
      {
        name = "NixOS";
        options.path = pkgs.linkFarm "grafana-dashboards" [
          {
            name = "node-exporter-full.json";
            path = ./node_exporter_full.json;
          }
          {
            name = "akvorado-flows.json";
            path = pkgs.writeText "akvorado-flows.json" (builtins.toJSON (import ./akvorado.nix));
          }
          {
            name = "nginx-logs.json";
            path = pkgs.writeText "nginx-logs.json" (
              builtins.toJSON {
                title = "Nginx Logs";
                uid = "nginx-logs";
                editable = false;
                panels = [
                  {
                    type = "logs";
                    title = "Access Logs";
                    gridPos = {
                      x = 0;
                      y = 0;
                      w = 24;
                      h = 20;
                    };
                    datasource = {
                      type = "loki";
                      uid = "loki";
                    };
                    targets = [
                      {
                        expr = ''{syslog_identifier="nginx"}'';
                        refId = "A";
                      }
                    ];
                    options = {
                      showTime = true;
                      showLabels = true;
                      wrapLogMessage = true;
                      sortOrder = "Descending";
                      enableLogDetails = true;
                    };
                  }
                ];
                templating.list = [ ];
                time = {
                  from = "now-1h";
                  to = "now";
                };
                refresh = "5s";
              }
            );
          }
        ];
      }
    ];
  };
}
