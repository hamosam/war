const http = require("http");
const { WebSocketServer, WebSocket } = require("ws");

const PORT = process.env.PORT || 10000;
const rooms = new Map(); // roomCode -> { host: WebSocket | null, clients: Set<WebSocket> }

const server = http.createServer((req, res) => {
  res.writeHead(200, {
    "Content-Type": "text/plain; charset=utf-8",
    "Access-Control-Allow-Origin": "*",
  });
  res.end("Ashen Crown Relay OK\n");
});

const wss = new WebSocketServer({ server });

function getOrCreateRoom(code) {
  if (!rooms.has(code)) {
    rooms.set(code, { host: null, clients: new Set() });
  }
  return rooms.get(code);
}

function cleanupSocket(ws) {
  const code = ws._room;
  if (!code || !rooms.has(code)) return;
  const room = rooms.get(code);
  if (room.host === ws) {
    room.host = null;
  }
  room.clients.delete(ws);
  if (!room.host && room.clients.size === 0) {
    rooms.delete(code);
  }
  ws._room = null;
}

wss.on("connection", (ws) => {
  ws.isAlive = true;
  ws._room = null;
  ws._role = null;

  ws.on("pong", () => {
    ws.isAlive = true;
  });

  ws.on("message", (raw) => {
    let msg;
    try {
      msg = JSON.parse(raw.toString("utf8"));
    } catch {
      return;
    }
    if (!msg || typeof msg !== "object") return;

    if (msg.type === "join") {
      const code = String(msg.room || "").trim();
      const role = msg.role === "host" ? "host" : "client";
      if (!code) return;

      cleanupSocket(ws);
      const room = getOrCreateRoom(code);
      ws._room = code;
      ws._role = role;
      ws._uid = String(msg.uid || "");
      ws._peerId = Number(msg.peer_id || 0);

      if (role === "host") {
        room.host = ws;
      } else {
        room.clients.add(ws);
      }

      ws.send(JSON.stringify({ type: "joined", room: code, role }));
      return;
    }

    const code = ws._room;
    if (!code || !rooms.has(code)) return;
    const room = rooms.get(code);

    if (msg.type === "to_clients" && ws._role === "host") {
      const out = JSON.stringify({ type: "relay", data: msg.data });
      const targetPeer = Number(msg.target_peer || 0);
      if (targetPeer > 0) {
        let delivered = false;
        for (const client of room.clients) {
          if (client.readyState === WebSocket.OPEN && client._peerId === targetPeer) {
            client.send(out);
            delivered = true;
            break;
          }
        }
        if (!delivered) {
          for (const client of room.clients) {
            if (client.readyState === WebSocket.OPEN) {
              client.send(out);
            }
          }
        }
      } else {
        for (const client of room.clients) {
          if (client.readyState === WebSocket.OPEN) {
            client.send(out);
          }
        }
      }
    } else if (msg.type === "to_host" && ws._role === "client") {
      if (room.host && room.host.readyState === WebSocket.OPEN) {
        room.host.send(JSON.stringify({ type: "relay", data: msg.data }));
      }
    }
  });

  ws.on("close", () => cleanupSocket(ws));
  ws.on("error", () => cleanupSocket(ws));
});

// Keep-alive ping every 25s for mobile/tablet NAT & Render
const interval = setInterval(() => {
  for (const ws of wss.clients) {
    if (!ws.isAlive) {
      cleanupSocket(ws);
      ws.terminate();
      continue;
    }
    ws.isAlive = false;
    ws.ping();
  }
}, 25000);

wss.on("close", () => clearInterval(interval));

server.listen(PORT, () => {
  console.log(`Ashen Crown Relay listening on port ${PORT}`);
});
