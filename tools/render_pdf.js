// Render an HTML file to PDF with Chromium (Playwright).
// Usage: node tools/render_pdf.js <input.html> <output.pdf> [footerLabel]
const { chromium } = require('/Users/johan/slides/node_modules/playwright-core');
const path = require('path');
(async () => {
  const [,, input, output, footerLabel] = process.argv;
  if (!input || !output) { console.error('usage: render_pdf.js in.html out.pdf [footer]'); process.exit(1); }
  const browser = await chromium.launch({
    executablePath: '/Users/johan/Library/Caches/ms-playwright/chromium-1254/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
    headless: true,
  });
  const page = await browser.newPage();
  await page.goto('file://' + path.resolve(input), { waitUntil: 'load' });
  await page.waitForTimeout(900);
  // Wait for images and fonts.
  await page.evaluate(async () => {
    if (document.fonts && document.fonts.ready) await document.fonts.ready;
    await Promise.all(Array.from(document.images).map(img => img.complete ? Promise.resolve() : new Promise(r => { img.onload = r; img.onerror = r; })));
  });
  const label = footerLabel || 'PhantomMap · Murod Olimjonov 230782 · CS1-23';
  const noFooter = label === 'none';
  const pdfOpts = {
    path: output,
    printBackground: true,
    preferCSSPageSize: true,
    displayHeaderFooter: !noFooter,
    headerTemplate: '<div></div>',
    footerTemplate: noFooter ? '<div></div>' : `<div style="width:100%;font-family:Menlo,monospace;font-size:7px;color:#6b7280;padding:0 17mm;display:flex;justify-content:space-between;"><span>${label}</span><span><span class="pageNumber"></span> / <span class="totalPages"></span></span></div>`,
    margin: { top: '0mm', bottom: '0mm', left: '0mm', right: '0mm' },
  };
  if (!noFooter) pdfOpts.format = 'A4';
  await page.pdf(pdfOpts);
  await browser.close();
  console.log('wrote', output);
})();
