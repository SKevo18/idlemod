-- Connections to servers, which never make the game wait.

local core = require "restomod.core"
local overlay = require "restomod.overlay"

-- connect("tcp" or "udp", host, port) returns a connection at once, without waiting for the server:
--   connection:status()   "connecting", "open", or "closed" and the reason
--   connection:send(bytes), connection:receive() -> bytes or nil, for UDP one packet
--   connection:address()  the IP address of the server
--   connection:close()
local network = {connect = core.connect}

local requests = {}

overlay.listen("frame", function()
    for i = #requests, 1, -1 do
        local request = requests[i]
        local status, answer = request.core:result()
        if status or answer then
            table.remove(requests, i)
            local ok, message = pcall(request.handler, status, answer)
            if not ok then restomod.log("error in the handler of a request: %s", message) end
        end
    end
end)

-- http("GET" or "POST", url, body, handler) asks a web server and goes on at once. In a later frame handler(status, body)
-- gets the answer, or handler(nil, problem) runs if there is none. The body can be nil.
function network.http(method, url, body, handler)
    requests[#requests + 1] = {core = core.request(method, url, body), handler = handler}
    overlay.start()
end

return network
