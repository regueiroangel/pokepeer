
const net = require('net');
const fs = require('fs');
const log = m => fs.appendFileSync('peer_log.txt', m + '\n');
const frame = (type, s) => { const b = Buffer.from(s, 'utf8'); const h = Buffer.alloc(5); h.writeUInt32BE(b.length + 1, 0); h[4] = type; return Buffer.concat([h, b]); };
const srv = net.createServer(c => {
  c.on('data', d => { log('node servidor recibe: ' + d.slice(5).toString()); c.write(frame(9, 'respuesta-node')); });
});
srv.listen(45691, '127.0.0.1', () => log('node escuchando 45691'));
let done = false;
const timer = setInterval(() => {
  if (!done && fs.existsSync('port_ready.txt')) {
    done = true;
    const c = net.connect(45690, '127.0.0.1', () => { log('node cliente conectado'); c.write(frame(7, 'saludo-node')); });
    c.on('data', d => { log('node cliente recibe: ' + d.slice(5).toString()); c.end(); });
    c.on('error', e => log('node client error: ' + e.message));
  }
}, 200);
setTimeout(() => { clearInterval(timer); srv.close(); process.exit(0); }, 20000);
