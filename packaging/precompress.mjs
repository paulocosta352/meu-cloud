// .br and .gz copies of the web app's text files, so the server can
// serve them precompressed. In a separate module so it can be tested.
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

export function precompressWeb(dir) {
  const types = new Set([
    ".js",
    ".mjs",
    ".wasm",
    ".html",
    ".json",
    ".css",
    ".svg",
    ".ttf",
    ".otf",
  ]);
  for (const entry of fs.readdirSync(dir, {
    withFileTypes: true,
    recursive: true,
  })) {
    if (!entry.isFile() || !types.has(path.extname(entry.name))) continue;
    const file = path.join(entry.parentPath, entry.name);
    const data = fs.readFileSync(file);
    if (data.length < 1024) continue;
    const brotli = {
      [zlib.constants.BROTLI_PARAM_QUALITY]: 11,
      [zlib.constants.BROTLI_PARAM_SIZE_HINT]: data.length,
    };
    fs.writeFileSync(
      `${file}.br`,
      zlib.brotliCompressSync(data, { params: brotli }),
    );
    fs.writeFileSync(`${file}.gz`, zlib.gzipSync(data, { level: 9 }));
  }
}
