#!/usr/bin/env nu

# account usage for the bar. each provider turns its usage api into:
#   { windows: [{ name, pct, len, left }], notes: [string] }
# first window is the short one that gets the pace arrow. a fetch that got
# told no is just { code }

# same client claude code logs in with
const CLAUDE_CLIENT_ID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
const CLAUDE_USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
const CLAUDE_TOKEN_URL = "https://platform.claude.com/v1/oauth/token"

# lifted outta the codex binary
const CODEX_CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann"
const CODEX_USAGE_URL = "https://chatgpt.com/backend-api/wham/usage"
const CODEX_TOKEN_URL = "https://auth.openai.com/oauth/token"

# gemini is whatever the antigravity cli is logged into. agy talks to daily,
# not prod
const AGY_API = "https://daily-cloudcode-pa.googleapis.com/v1internal"
const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"

def log [msg: string] {
  $"[(date now | format date '%H:%M:%S')] ($msg)" | print -e
}

def main [] {
  print -e "usage: llm-waybar <claude|openai|gemini>"
  exit 1
}

# the limit's per account and every open claude code polls this thing too.
# after a lil burst there's about one ask per 3-5min left over for us
def "main claude" [--fetch] {
  let creds_path = $"($env.HOME)/.claude/.credentials.json"
  poll claude $fetch 5min {|| claude_usage $creds_path }
}

def "main openai" [--fetch] {
  let auth_path = ($env.CODEX_HOME? | default $"($env.HOME)/.codex") | path join auth.json
  poll openai $fetch 20sec {|| codex_usage $auth_path }
}

# google is twitchy about other stuff riding on antigravity logins and these
# are 5h windows anyway, so go slow
def "main gemini" [--fetch] {
  poll gemini $fetch 5min {|| agy_usage }
}

# waybar runs a copy of every module per monitor and token refreshes rotate,
# so only one of us gets to talk to the api. whoever's holding the lock does
# the fetching, the rest just repeat its last line
def poll [name: string, fetching: bool, fastest: duration, fetch: closure] {
  let dir = $env.XDG_RUNTIME_DIR? | default /tmp | path join llm-waybar
  mkdir $dir
  let last = $dir | path join $"($name).json"

  if not $fetching {
    mut shown = ""
    loop {
      # bails with 75 if someone else has the lock. otherwise that's us
      # fetching, and it only comes back if the fetcher died
      try { ^flock -n -E 75 ($dir | path join $"($name).lock") $nu.current-exe $env.CURRENT_FILE $name --fetch }
      let line = try { open --raw $last | str trim } catch { "" }
      if $line != "" and $line != $shown {
        print $line
        $shown = $line
      }
      sleep 5sec
    }
  }

  # whatever's in there is from the last fetcher
  rm -f $last

  mut last_change = (date now)
  mut prev_sig = ""
  mut fails = 0
  # nobody says what their rate limit is, so every 429 doubles how long we
  # wait between asks and it creeps back down while things work
  mut floor = $fastest

  loop {
    let usage = do $fetch

    if ($usage | get -o windows) == null {
      $fails = $fails + 1
      if ($usage | get -o code) == 429 { $floor = [($floor * 2) 30min] | math min }
      let step = [2min 5min 10min 20min] | get ([$fails 4] | math min | $in - 1)
      # no point retrying sooner than we'd normally ask
      let backoff = [$step $fastest] | math max
      log $"no usage, backoff ($backoff)"
      # a bad fetch or two isn't worth blinking outta the bar over
      if $fails >= 3 { emit $last '{"text": ""}' }
      sleep $backoff
      continue
    }
    $fails = 0

    let now = (date now)
    let sig = $usage.windows | each {|w| $w.pct | into string } | append $usage.notes | str join "|"
    if $sig != $prev_sig {
      $last_change = $now
      $prev_sig = $sig
    }

    # nobody's using it, get outta the bar
    let idle = $now - $last_change
    if $idle > 1hr or ($usage.windows | is-empty) {
      emit $last '{"text": ""}'
    } else {
      emit $last (render $usage)
    }

    let wait = if $idle > 1hr {
      10min
    } else if $idle < 2min {
      20sec
    } else if $idle < 10min {
      1min
    } else if $idle < 30min {
      3min
    } else {
      5min
    }
    sleep ([$wait $floor] | math max)
    $floor = [($floor * 0.9) $fastest] | math max
  }
}

def emit [last: string, line: string] {
  print $line
  # mv so nobody reads half a line
  $line | save -f $"($last).tmp"
  ^mv -f $"($last).tmp" $last
}

def render [u: record]: nothing -> string {
  let a = $u.windows | first

  # burning faster or slower than a steady drip thru the window?
  let elapsed = if $a.len > 0sec { ($a.len - $a.left) / $a.len * 100 } else { 0 }
  let pace = if $elapsed > 0 { $a.pct / $elapsed } else { 0.0 }
  let arrow = if $pace > 1.05 { "↑" } else if $pace < 0.95 { "↓" } else { "→" }

  let rest = $u.windows | skip 1 | each {|w|
    let unit = if $w.len >= 7day { "w" } else if $w.len >= 1day { "d" } else { "h" }
    $"($w.pct | math round)%($unit)"
  }
  let text = [$"($a.pct | math round)% ($arrow) ⧖(fmt_duration $a.left)"] | append $rest | str join " · "

  let worst = $u.windows | get pct | math max
  let class = if $worst >= 90 { "critical" } else if $worst >= 75 { "warning" } else { "" }

  let tooltip = $u.windows
    | each {|w| $"($w.name): ($w.pct | math round)% · resets (fmt_duration $w.left)" }
    | append $u.notes
    | str join "\n"

  { text: $text, tooltip: $tooltip, class: $class } | to json -r
}

def fmt_duration [d: duration]: nothing -> string {
  let secs = ($d | into int) // 1_000_000_000
  if $secs <= 0 {
    "now"
  } else if $secs >= 86400 {
    $"($secs // 86400)d(($secs mod 86400) // 3600)h"
  } else {
    $"($secs // 3600)h(($secs mod 3600) // 60 | fill -a r -c '0' -w 2)m"
  }
}

def window_name [len: duration]: nothing -> string {
  if $len == 7day {
    "weekly"
  } else if $len >= 1day {
    $"($len // 1day)d"
  } else {
    $"($len // 1hr)h"
  }
}

# anything with a token in it goes over stdin so it stays outta ps. so it's
# either secret headers or a secret body, never both
def curl_authed [url: string, headers: list<string>, body?: string]: nothing -> record {
  let post = if $body == null { [] } else { [-d $body] }
  $headers | str join "\n" | ^curl -s -m 30 -w "\n%{http_code}" -H @- ...$post $url | complete | curl_parse
}

def curl_post [url: string, body: string, type?: string]: nothing -> record {
  let headers = if $type == null { [] } else { [-H $"Content-Type: ($type)"] }
  $body | ^curl -s -m 30 -w "\n%{http_code}" ...$headers -d @- $url | complete | curl_parse
}

def curl_parse []: record -> record {
  let lines = $in.stdout | lines
  if ($lines | is-empty) { return { code: 0, body: null } }
  {
    code: (try { $lines | last | str trim | into int } catch { 0 })
    body: (try { $lines | drop 1 | str join "\n" | from json } catch { null })
  }
}

def claude_usage [creds_path: string]: nothing -> any {
  mut token = claude_token $creds_path false
  if $token == null { return null }

  mut r = claude_fetch $token
  if $r.code == 401 {
    log "401, forcing refresh"
    $token = claude_token $creds_path true
    if $token == null { return null }
    $r = claude_fetch $token
  }
  if $r.code != 200 or $r.body == null {
    log $"fetch failed code=($r.code)"
    return { code: $r.code }
  }

  let u = $r.body
  let now = date now
  let windows = [[key len]; [five_hour 5hr] [seven_day 7day]] | each {|w|
    let v = $u | get -o $w.key | default {}
    let reset = $v | get -o resets_at
    {
      name: (window_name $w.len)
      pct: ($v | get -o utilization | default 0)
      len: $w.len
      # no reset time till something's been used, so the whole window's left
      left: (if $reset == null { $w.len } else { ($reset | into datetime) - $now })
    }
  }

  # per model limits
  let models = [[key name]; [seven_day_opus opus] [seven_day_sonnet sonnet]] | each {|m|
    let v = $u | get -o $m.key
    if $v != null { $"($m.name) 7d: ($v | get -o utilization | default 0 | math round)%" }
  } | compact

  let spend = $u | get -o spend | default {}
  let extra = if ($spend | get -o enabled | default false) {
    # minor units, aka cents
    let used = ($spend | get -o used.amount_minor | default 0) / 100 | math round --precision 2
    let limit = ($spend | get -o limit.amount_minor | default 0) / 100 | math round --precision 2
    [$"extra: $($used)/$($limit)"]
  } else { [] }

  { windows: $windows, notes: [...$models ...$extra] }
}

def claude_fetch [token: string]: nothing -> record {
  curl_authed $CLAUDE_USAGE_URL [
    $"Authorization: Bearer ($token)"
    "Content-Type: application/json"
  ]
}

# -> access token
# claude code refreshes its own, so same as codex this only ends up
# refreshing on boxes where claude never runs
def claude_token [creds_path: string, force: bool]: nothing -> any {
  let creds = try { open --raw $creds_path | from json } catch { return null }
  let oauth = $creds | get -o claudeAiOauth | default {}
  let token = $oauth | get -o accessToken | default ""
  if ($token | is-empty) { return null }

  # expiresAt is ms
  let now = (date now | into int) // 1_000_000
  if not $force and ($oauth | get -o expiresAt | default 0) > ($now + 60000) {
    return $token
  }

  let refresh = $oauth | get -o refreshToken | default ""
  if ($refresh | is-empty) { log "no refresh token"; return null }
  log "refreshing token"

  let body = {
    grant_type: refresh_token
    refresh_token: $refresh
    client_id: $CLAUDE_CLIENT_ID
    scope: ($oauth | get -o scopes | default [] | str join " ")
  } | to json -r
  let r = curl_post $CLAUDE_TOKEN_URL $body application/json
  let new = $r.body | default {} | get -o access_token | default ""
  if $r.code != 200 or ($new | is-empty) {
    log $"refresh failed code=($r.code)"
    return null
  }

  # the old refresh token is dead now, gotta get this one back on disk or
  # claude is logged out
  let updated = $creds | upsert claudeAiOauth ($oauth | merge {
    accessToken: $new
    refreshToken: ($r.body | get -o refresh_token | default $refresh)
    expiresAt: ($now + ($r.body | get -o expires_in | default 0) * 1000)
  })
  let tmp = $"($creds_path).waybar.tmp"
  "" | save -f $tmp
  ^chmod 600 $tmp
  $updated | to json | save -f $tmp
  ^mv -f $tmp $creds_path

  $new
}

def codex_usage [auth_path: string]: nothing -> any {
  mut auth = codex_token $auth_path false
  if $auth == null { return null }

  mut r = codex_fetch $auth
  if $r.code == 401 {
    log "401, forcing refresh"
    $auth = codex_token $auth_path true
    if $auth == null { return null }
    $r = codex_fetch $auth
  }
  if $r.code != 200 or $r.body == null {
    log $"fetch failed code=($r.code)"
    return { code: $r.code }
  }

  let u = $r.body
  let windows = codex_windows ($u | get -o rate_limit)

  # per model limits
  let extra = $u | get -o additional_rate_limits | default [] | each {|l|
    codex_windows ($l | get -o rate_limit) | each {|w|
      $"($l | get -o limit_name | default '?') ($w.name): ($w.pct | math round)%"
    }
  } | flatten

  let credits = $u | get -o credits | default {}
  let notes = [
    ...$extra
    ...(if ($credits | get -o has_credits | default false) { [$"credits: ($credits | get -o balance | default '?')"] } else { [] })
    $"plan: ($u | get -o plan_type | default '?')"
  ]

  { windows: $windows, notes: $notes }
}

def codex_windows [rl: any]: nothing -> list {
  [primary_window secondary_window]
  | each {|k| $rl | default {} | get -o $k }
  | compact
  | each {|w|
    let len = ($w | get -o limit_window_seconds | default 0) * 1sec
    {
      name: (window_name $len)
      pct: ($w | get -o used_percent | default 0)
      len: $len
      left: (($w | get -o reset_after_seconds | default 0) * 1sec)
    }
  }
}

def codex_fetch [auth: record]: nothing -> record {
  curl_authed $CODEX_USAGE_URL [
    $"Authorization: Bearer ($auth.token)"
    $"ChatGPT-Account-Id: ($auth.account)"
    "User-Agent: codex-cli"
  ]
}

def jwt_exp [token: string]: nothing -> int {
  try {
    $token | split row "." | get 1 | decode base64 --url --nopad | decode utf-8 | from json | get exp
  } catch { 0 }
}

# -> { token, account }
# the access token is good for like 10 days and codex refreshes its own, so
# we only end up refreshing on boxes where codex never runs
def codex_token [auth_path: string, force: bool]: nothing -> any {
  let auth = try { open --raw $auth_path | from json } catch { return null }
  let tokens = $auth | get -o tokens | default {}
  let token = $tokens | get -o access_token | default ""
  let account = $tokens | get -o account_id | default ""
  if ($token | is-empty) { return null }

  let now = (date now | into int) // 1_000_000_000
  if not $force and (jwt_exp $token) > ($now + 60) {
    return { token: $token, account: $account }
  }

  let refresh = $tokens | get -o refresh_token | default ""
  if ($refresh | is-empty) { log "no refresh token"; return null }
  log "refreshing token"

  let body = { grant_type: refresh_token, refresh_token: $refresh, client_id: $CODEX_CLIENT_ID } | url build-query
  let r = curl_post $CODEX_TOKEN_URL $body
  let new = $r.body | default {} | get -o access_token | default ""
  if $r.code != 200 or ($new | is-empty) {
    log $"refresh failed code=($r.code)"
    return null
  }

  # the old refresh token is dead now, gotta get this one back on disk or
  # codex is logged out
  let updated = $auth
    | upsert tokens ($tokens | merge {
      access_token: $new
      refresh_token: ($r.body | get -o refresh_token | default $refresh)
      id_token: ($r.body | get -o id_token | default ($tokens | get -o id_token))
    })
    | upsert last_refresh (date now | date to-timezone UTC | format date "%Y-%m-%dT%H:%M:%S%.6fZ")
  let tmp = $"($auth_path).waybar.tmp"
  "" | save -f $tmp
  ^chmod 600 $tmp
  $updated | to json | save -f $tmp
  ^mv -f $tmp $auth_path

  { token: $new, account: $account }
}

def agy_usage []: nothing -> any {
  let q = agy_fetch
  if ($q | get -o models) == null { return $q }
  let now = date now

  # every gemini model points at the same 5h pool, or at least a few of em
  let windows = $q.models
    | transpose key v
    | where {|m| ($m.key | str starts-with gemini) and ($m.v | get -o quotaInfo.resetTime) != null }
    | group-by {|m| $m.v.quotaInfo | to json -r } --to-table
    | each {|g|
      let qi = $g.items.0.v.quotaInfo
      {
        name: (if ($g.items | length) > 1 { "gemini 5h" } else { $"($g.items.0.v | get -o displayName | default $g.items.0.key) 5h" })
        pct: ((1 - ($qi | get -o remainingFraction | default 0)) * 100)
        len: 5hr
        left: (($qi.resetTime | into datetime) - $now)
      }
    }
    | sort-by pct --reverse

  # the summary only knows about pools w/ a weekly limit, which rn is just
  # the claude and gpt one
  let pools = $q.summary | get -o groups | default [] | each {|g|
    $g | get -o buckets | default [] | each {|b|
      $"($g | get -o displayName | default '?') ($b | get -o window | default '?'): ((1 - ($b | get -o remainingFraction | default 0)) * 100 | math round)%"
    }
  } | flatten

  { windows: $windows, notes: ($pools | append $"plan: ($q.plan)") }
}

# our own access token and the project id get stashed here, agy's keyring
# entry is never written to
def agy_state_path []: nothing -> string {
  $env.XDG_RUNTIME_DIR? | default /tmp | path join gemini-waybar.json
}

def agy_fetch []: nothing -> any {
  let old = try { open --raw (agy_state_path) | from json } catch { {} }

  let auth = agy_token $old
  if $auth == null { return null }
  # the quota calls 403 for anything that doesn't say it's antigravity
  let headers = [
    $"Authorization: Bearer ($auth.access_token)"
    "Content-Type: application/json"
    "User-Agent: antigravity"
  ]
  let call = {|method, body| curl_authed $"($AGY_API):($method)" $headers ($body | to json -r) }

  let account = if ($old | get -o project) != null {
    $old | select project plan
  } else {
    let b = (do $call loadCodeAssist { metadata: { ideType: ANTIGRAVITY, pluginType: GEMINI } }).body | default {}
    {
      project: ($b | get -o cloudaicompanionProject)
      plan: ($b | get -o paidTier.name | default ($b | get -o currentTier.name) | default "?")
    }
  }

  let state = $old | merge $auth | merge $account
  if $state != $old {
    "" | save -f (agy_state_path)
    ^chmod 600 (agy_state_path)
    $state | to json | save -f (agy_state_path)
  }

  let models = do $call fetchAvailableModels { project: $account.project }
  let summary = do $call retrieveUserQuotaSummary { project: $account.project }
  if $models.code != 200 or $models.body == null {
    log $"quota fetch failed code=($models.code)"
    # wrong project? forget it and ask again next time
    if $models.code >= 400 and $models.code < 500 { rm -f (agy_state_path) }
    return { code: $models.code }
  }

  { plan: $account.plan, models: ($models.body | get -o models | default {}), summary: ($summary.body | default {}) }
}

# -> { access_token, expiry, client? }
def agy_token [old: record]: nothing -> any {
  # agy drops its login in a file when the keyring won't take it
  let file = $"($env.HOME)/.gemini/antigravity-cli/antigravity-oauth-token"
  let stored = try {
    ^secret-tool lookup service gemini username antigravity | from json | get token
  } catch {
    try { open --raw $file | from json | get token } catch {
      log "agy isn't logged in, nothing in the keyring or its token file"
      return null
    }
  }

  let soon = (date now) + 1min
  for t in [$stored $old] {
    let exp = try { $t.expiry | into datetime } catch { 0 | into datetime }
    if ($t | get -o access_token | is-not-empty) and $exp > $soon {
      return ($t | select access_token expiry)
    }
  }

  let refresh = $stored | get -o refresh_token | default ""
  if ($refresh | is-empty) { log "no refresh token"; return null }
  agy_refresh $refresh ($old | get -o client)
}

# google doesn't rotate refresh tokens so nothing to hand back to agy here
def agy_refresh [refresh: string, last: any]: nothing -> any {
  log "refreshing token"
  for c in ((if $last == null { [] } else { [$last] }) ++ (agy_clients)) {
    let r = curl_post $GOOGLE_TOKEN_URL ({
      grant_type: refresh_token
      refresh_token: $refresh
      client_id: $c.id
      client_secret: $c.secret
    } | url build-query)
    if $r.code == 200 {
      return {
        access_token: $r.body.access_token
        expiry: ((date now) + ($r.body.expires_in * 1sec) | format date "%+")
        client: $c
      }
    }
  }
  log "refresh failed"
  null
}

# okay yea it's nasty... the oauth client id and secret are baked into the agy
# binary and there's a few of em and they move around between versions. so
# fish em all out and let the caller try every pair
def agy_clients []: nothing -> list {
  let bin = try { which agy | get 0.path | path expand } catch { return [] }
  let fish = {|re| with-env { LC_ALL: C } { ^grep -a -o -E $re $bin | lines | uniq } }
  let ids = do $fish '[0-9]+-[a-z0-9]{32}\.apps\.googleusercontent\.com'
  let secrets = do $fish 'GOCSPX-[A-Za-z0-9_-]{28}'
  $ids | each {|id| $secrets | each {|s| { id: $id, secret: $s } } } | flatten
}
