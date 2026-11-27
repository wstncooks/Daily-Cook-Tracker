// Wraps src/app.html (the artifact source) into a standalone index.html you can open
// directly or host on GitHub Pages. Data is kept in that browser's localStorage.
import { readFileSync, writeFileSync } from "node:fs";
const body = readFileSync(new URL("../src/app.html", import.meta.url), "utf8");
const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes">
<meta name="theme-color" content="#0B7A62">
<style>:root{padding-top:env(safe-area-inset-top,0px);padding-bottom:env(safe-area-inset-bottom,0px)}body{margin:0}img{max-width:100%}[hidden]{display:none!important}</style>
</head>
<body>
${body}
</body>
</html>
`;
writeFileSync(new URL("../index.html", import.meta.url), html);
console.log("Wrote index.html");
