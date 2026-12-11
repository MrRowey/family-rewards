import { createInterface } from 'node:readline';
import { startLanProxy } from './windows-lan-proxy.mjs';

const input = createInterface({ input: process.stdin, crlfDelay: Infinity });
let proxy;
let stopping = false;
const lease = setTimeout(stop, 12_000);

function stop() {
  if (stopping) return;
  stopping = true;
  clearTimeout(lease);
  if (proxy) {
    proxy.close();
    proxy.closeAllConnections();
  }
  input.close();
  process.stdin.destroy();
}

input.on('close', stop);
input.on('line', (line) => {
  if (!proxy) {
    try {
      if (line.length > 256) throw new Error('Invalid relay configuration');
      proxy = startLanProxy(JSON.parse(line.trim()));
      proxy.on('error', () => {
        console.error('Selected LAN listener could not start or continue.');
        process.exitCode = 1;
        stop();
      });
      proxy.once('listening', () => console.log(`LAN relay listening on ${proxy.address().port}`));
    } catch {
      console.error('Invalid selected LAN relay configuration.');
      process.exitCode = 1;
      stop();
      return;
    }
  } else if (line !== 'continue') {
    stop();
    return;
  }
  lease.refresh();
});
