local wd_armed = {}

local function wd_key(dis, outgoing)
	if outgoing then
		return "wd_"..ntop(dis_ipsrc(dis))..":"..dis.tcp.th_sport.."_"..ntop(dis_ipdst(dis))..":"..dis.tcp.th_dport
	else
		return "wd_"..ntop(dis_ipdst(dis))..":"..dis.tcp.th_dport.."_"..ntop(dis_ipsrc(dis))..":"..dis.tcp.th_sport
	end
end

function tls_watchdog_fire(name, data)
	wd_armed[name] = nil
	if b_debug then DLOG("tls_watchdog: firing RST for "..name) end
	rawsend_dissect(data.dis, data.opts)
end

function tls_watchdog(ctx, desync)
	if not desync.dis.tcp then
		if not desync.dis.icmp then instance_cutoff_shim(ctx, desync) end
		return
	end
	local key = wd_key(desync.dis, desync.outgoing)
	if desync.outgoing then
		if bitand(desync.dis.tcp.th_flags, TH_RST + TH_FIN) ~= 0 then
			wd_armed[key] = nil
			timer_del(key)
			instance_cutoff_shim(ctx, desync)
			return
		end
		if desync.l7payload == "tls_client_hello" and replay_first(desync) then
			if wd_armed[key] then
				return
			end
			local rst_dis = deepcopy(desync.dis)
			dis_reverse(rst_dis)
			rst_dis.payload = ""
			rst_dis.tcp.th_flags = TH_RST
			rst_dis.tcp.th_win = 0
			rst_dis.tcp.options = {}
			if rst_dis.ip then
				rst_dis.ip.ip_ttl = 64
			elseif rst_dis.ip6 then
				rst_dis.ip6.ip6_hlim = 64
			end
			local timeout_ms = tonumber(desync.arg and desync.arg.timeout)
			if not timeout_ms or timeout_ms <= 0 then timeout_ms = 500 end
			wd_armed[key] = true
			if b_debug then DLOG("tls_watchdog: armed "..key.." timeout="..timeout_ms.."ms") end
			timer_set(key, "tls_watchdog_fire", timeout_ms, true, {dis = rst_dis, opts = {fwmark = desync.fwmark}})
		end
	else
		if #desync.dis.payload > 0 or bitand(desync.dis.tcp.th_flags, TH_RST + TH_FIN) ~= 0 then
			if wd_armed[key] then
				if b_debug then DLOG("tls_watchdog: cancelled "..key) end
				wd_armed[key] = nil
				timer_del(key)
			end
			instance_cutoff_shim(ctx, desync)
		end
	end
end
