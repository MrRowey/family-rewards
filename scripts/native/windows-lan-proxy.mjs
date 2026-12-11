import { createServer, request } from 'node:http';
import { isIPv4 } from 'node:net';

function ipv4Number(address) {
  return address.split('.').reduce((value, byte) => value * 256 + Number(byte), 0);
}

export function createLanScope(address, prefixLength) {
  if (!isIPv4(address) || !Number.isInteger(prefixLength) || prefixLength < 8 || prefixLength > 30) {
    throw new Error('An explicit IPv4 address and usable subnet are required');
  }
  const mask = (0xffffffff << (32 - prefixLength)) >>> 0;
  const selected = ipv4Number(address);
  const network = (selected & mask) >>> 0;
  const broadcast = network + (0xffffffff - mask);
  if (selected === network || selected === broadcast) {
    throw new Error('The selected IPv4 address must be a usable host');
  }
  return {
    address,
    allowsPeer(peer) {
      if (!isIPv4(peer)) return false;
      const value = ipv4Number(peer);
      return value > network && value < broadcast;
    },
  };
}

const hopByHop = [
  'connection', 'keep-alive', 'proxy-authenticate', 'proxy-authorization',
  'proxy-connection', 'te', 'trailer', 'transfer-encoding', 'upgrade',
];

function endToEndHeaders(headers) {
  const result = { ...headers };
  const connectionFields = (headers.connection ?? '').split(',').map(field => field.trim().toLowerCase());
  for (const field of [...hopByHop, ...connectionFields]) delete result[field];
  return result;
}

// The caller owns Windows profile and interface validation. The application and
// database keep their loopback bindings independently of this HTTP listener.
export function startLanProxy({ address, prefixLength, listenPort, appPort }) {
  if (!Number.isInteger(listenPort) || listenPort < 0 || listenPort > 65535 ||
      !Number.isInteger(appPort) || appPort < 1 || appPort > 65535) {
    throw new Error('Valid HTTP ports are required');
  }
  const scope = createLanScope(address, prefixLength);
  const server = createServer({ headersTimeout: 15_000, requestTimeout: 120_000 }, (incoming, outgoing) => {
    const { socket, url } = incoming;
    const authority = `${address}:${socket.localPort}`;
    if (socket.localAddress !== address || !scope.allowsPeer(socket.remoteAddress) ||
        incoming.headers.host !== authority || !url?.startsWith('/') || url.startsWith('//') || url.startsWith('/\\')) {
      outgoing.writeHead(403, { Connection: 'close' }).end();
      return;
    }

    const headers = endToEndHeaders(incoming.headers);
    for (const name of Object.keys(headers)) {
      if (name === 'forwarded' || name === 'x-real-ip' || name.startsWith('x-forwarded-')) delete headers[name];
    }
    headers.host = authority;
    headers['x-forwarded-for'] = socket.remoteAddress;
    headers['x-forwarded-host'] = authority;
    headers['x-forwarded-proto'] = 'http';

    const upstream = request({
      hostname: '127.0.0.1', port: appPort, path: url, method: incoming.method, headers,
      timeout: 120_000,
    }, (response) => {
      outgoing.writeHead(response.statusCode, endToEndHeaders(response.headers));
      response.on('error', () => outgoing.destroy());
      response.pipe(outgoing);
    });
    upstream.on('error', () => {
      if (outgoing.headersSent) outgoing.destroy();
      else outgoing.writeHead(502, { Connection: 'close' }).end();
    });
    upstream.on('timeout', () => upstream.destroy());
    incoming.on('error', () => upstream.destroy());
    outgoing.on('close', () => upstream.destroy());
    incoming.pipe(upstream);
  });
  server.on('connection', (socket) => {
    if (socket.localAddress !== scope.address || !scope.allowsPeer(socket.remoteAddress)) socket.destroy();
  });
  // Never relay raw tunnels or protocols that bypass the HTTP handler.
  server.on('connect', (_request, socket) => socket.destroy());
  server.on('upgrade', (_request, socket) => socket.destroy());
  return server.listen({ host: scope.address, port: listenPort, exclusive: true });
}
