/* Walculator — EPANET 2.3 Web Worker.
 * Loads the emscripten module (walc_epanet.js / .wasm, same folder) and runs
 * simulations off the UI thread.
 * Messages in:  {id, cmd:'version'} | {id, cmd:'run', inp:String, flags:int}
 * Messages out: {id, ok:true, version:int} | {id, ok:true, json:String} | {id, ok:false, error:String}
 */
/* global WalcEpanet, importScripts */
'use strict';
importScripts('walc_epanet.js');

var modulePromise = null;
function engine() {
  if (!modulePromise) {
    var base = self.location.href.replace(/[^/]*$/, '');
    modulePromise = WalcEpanet({ locateFile: function (p) { return base + p; } });
  }
  return modulePromise;
}

self.onmessage = function (e) {
  var msg = e.data || {};
  var id = msg.id;
  engine().then(function (M) {
    if (msg.cmd === 'version') {
      self.postMessage({ id: id, ok: true, version: M._walc_epanet_version() });
      return;
    }
    if (msg.cmd !== 'run') throw new Error('unknown command ' + msg.cmd);
    var pInp = M.stringToNewUTF8(String(msg.inp || ''));
    var pDir = M.stringToNewUTF8('/tmp');
    var json;
    try {
      var pOut = M._walc_epanet_run(pInp, pDir, msg.flags | 0);
      json = M.UTF8ToString(pOut);
      M._walc_free(pOut);
    } finally {
      M._free(pInp);
      M._free(pDir);
    }
    self.postMessage({ id: id, ok: true, json: json });
  }).catch(function (err) {
    self.postMessage({ id: id, ok: false, error: String((err && err.message) || err) });
  });
};
