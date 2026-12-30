-- Passive packet observer; optional additions go to the shared CDN list.
local log_path = yt_cdn_log_path or "/tmp/nfqws2-yt-observe/events.log"
local list_path = yt_cdn_list_path or "/etc/nfqws2/lists/youtube-cdn-ip.list"
local mode_path = yt_cdn_mode_path or "/etc/nfqws2/yt-cdn-observe.mode"
local timeout_ms, window_s = 6000, 120
local strong_threshold, probe_threshold = 2, 3
local list_limit = 128
local pending, serial = 0, 0
local recent = {}

local function read_mode()
    local f = io.open(mode_path, "r")
    if not f then return "log" end
    local mode, only, extra = f:read("*l"), f:read("*l"), f:read("*l")
    f:close()
    if (mode ~= "log" and mode ~= "log_add" and mode ~= "add") or extra then return "log" end
    if only then
        only = only:match("^only=(%d+%.%d+%.%d+%.%d+)$")
        if not only then return "log" end
    end
    return mode, only
end

local mode, only_ip = read_mode()
if yt_cdn_observe_mode == "log" or yt_cdn_observe_mode == "log_add" or yt_cdn_observe_mode == "add" then
    mode = yt_cdn_observe_mode
end

local function log(event, fields)
    if mode == "add" then return end
    local f = io.open(log_path, "a")
    if not f then return end
    local size = f:seek("end")
    if size and size < 131072 then
        f:write(os.date("!%Y-%m-%dT%H:%M:%SZ"), " ", event, " ", fields, "\n")
    end
    f:close()
end

local function ipv4(ip)
    local a, b, c, d = ip:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
    if not a then return end
    a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
    if a > 255 or b > 255 or c > 255 or d > 255 then return end
    return ((a * 256 + b) * 256 + c) * 256 + d
end

local function covered(ip)
    local n = ipv4(ip)
    if not n then return nil end
    local f = io.open(list_path, "r")
    if not f then return nil end
    local size = 0
    for line in f:lines() do
        local entry = line:match("^%s*([^%s#]+)")
        if entry and not entry:find(":", 1, true) then
            size = size + 1
            local addr, bits = entry:match("^([%d.]+)/(%d+)$")
            if not addr then addr, bits = entry, 32 end
            local base = ipv4(addr)
            bits = tonumber(bits)
            if not base or bits > 32 then
                f:close()
                return nil
            end
            local block = 2 ^ (32 - bits)
            if math.floor(n / block) == math.floor(base / block) then
                f:close()
                return true
            end
        end
    end
    f:close()
    return false, size
end

local function fields(state)
    return "host=" .. state.host .. " ip=" .. state.ip .. " flow=" .. state.serial
end

local function public_destination(ip)
    local a, b, c = ip:match("^(%d+)%.(%d+)%.(%d+)%.%d+$")
    if not a then return false end
    a, b, c = tonumber(a), tonumber(b), tonumber(c)
    return a > 0 and a < 224 and a ~= 10 and a ~= 127
        and not (a == 100 and b >= 64 and b <= 127)
        and not (a == 169 and b == 254)
        and not (a == 172 and b >= 16 and b <= 31)
        and not (a == 192 and (b == 168 or b == 0))
        and not (a == 198 and (b == 18 or b == 19 or (b == 51 and c == 100)))
        and not (a == 203 and b == 0 and c == 113)
end

local function add_candidate(state)
    if mode == "log" or (only_ip and only_ip ~= state.ip) or not public_destination(state.ip) then return end
    local listed, size = covered(state.ip)
    if listed ~= false then return end
    if size >= list_limit then
        log("auto_add_skipped", fields(state) .. " reason=list_full")
        return
    end
    local need_nl = false
    local rf = io.open(list_path, "rb")
    if rf then
        local sz = rf:seek("end")
        if sz and sz > 0 then
            rf:seek("set", sz - 1)
            if rf:read(1) ~= "\n" then need_nl = true end
        end
        rf:close()
    end
    local f = io.open(list_path, "a")
    if not f then
        log("auto_add_error", fields(state) .. " reason=open_failed")
        return
    end
    local entry = state.ip .. "/32"
    local written = f:write((need_nl and "\n" or "") .. entry .. "\n")
    local closed = f:close()
    if written and closed then
        log("auto_added", fields(state) .. " cidr=" .. entry)
    else
        log("auto_add_error", fields(state) .. " reason=write_failed")
    end
end

local function on_timeout(_, state)
    if state.done then return end
    state.done = true
    pending = pending - 1
    local strong = state.retransmissions >= 2
    local hit = covered(state.ip)
    log(strong and "no_tls_reply_seen" or "inconclusive", fields(state) .. " listed=" .. tostring(hit) ..
        " retransmissions=" .. state.retransmissions)
    if hit ~= false then return end

    local now, count = os.time(), 0
    for key, bucket in pairs(recent) do
        if now >= bucket.expires then recent[key] = nil
        else count = count + 1 end
    end
    local key = state.host .. " " .. state.ip
    local bucket = recent[key]
    if not bucket then
        if count >= 256 then return end
        bucket = { expires = now + window_s, timeouts = 0, failures = 0 }
        recent[key] = bucket
    end
    bucket.timeouts = bucket.timeouts + 1
    if strong then
        bucket.failures = bucket.failures + 1
        if bucket.failures == strong_threshold then
            log("would_add", fields(state) .. " cidr=" .. state.ip .. "/32 failures=" .. strong_threshold)
        end
    end
    if bucket.timeouts == probe_threshold then
        if bucket.failures < strong_threshold then
            log("probe_candidate", fields(state) .. " timeouts=" .. bucket.timeouts .. " window_s=" .. window_s)
        end
        add_candidate(state)
    end
end

function yt_cdn_observe(_, d)
    local tcp, target, track = d.dis.tcp, d.target, d.track
    if not tcp or not target or target.port ~= 443 or not target.ip or not track or not track.lua_state then return end
    local state = track.lua_state.yt_cdn_observer
    if not state then
        if not d.outgoing or d.l7payload ~= "tls_client_hello" or pending >= 128 then return end
        local host = track.hostname
        if not host or #host > 253 or not host:match("^[a-z0-9.-]+%.googlevideo%.com$") then return end
        local ip = ntop(target.ip)
        if not ip or not ipv4(ip) then return end
        serial = serial + 1
        state = {host = host, ip = ip, serial = serial, ack = tcp.th_ack,
            seq = tcp.th_seq, retransmissions = 0}
        track.lua_state.yt_cdn_observer = state
        timer_set("yt_cdn_" .. serial, on_timeout, timeout_ms, true, state)
        pending = pending + 1
        return
    end
    if state.done then return end
    local flags = tcp.th_flags
    local closed = flags % 2 == 1 or math.floor(flags / 4) % 2 == 1
    -- A later client ACK can prove server data arrived even when NFQUEUE missed it.
    local ack_delta = (tcp.th_ack - state.ack) % 4294967296
    local data_seen = d.outgoing and ack_delta > 1 and ack_delta < 2147483648
    local reply = data_seen or (not d.outgoing and #d.dis.payload > 0)
    if closed or reply then
        state.done = true
        pending = pending - 1
        timer_del("yt_cdn_" .. state.serial)
        if reply then
            recent[state.host .. " " .. state.ip] = nil
            log("reply_seen", fields(state) .. " evidence=" .. (data_seen and "client_ack" or "server_data"))
        else
            log("closed_early", fields(state))
        end
    elseif d.outgoing and #d.dis.payload > 0 and tcp.th_seq == state.seq
        and (not d.replay or d.replay_piece == 1) then
        state.retransmissions = state.retransmissions + 1
    end
end

log("started", "mode=" .. mode .. " only=" .. (only_ip or "all") .. " list=shared transport=ipv4_tcp timeout_ms=" .. timeout_ms ..
    " retrans_min=2 threshold=" .. strong_threshold .. " probe_threshold=" .. probe_threshold .. " window_s=" .. window_s)
