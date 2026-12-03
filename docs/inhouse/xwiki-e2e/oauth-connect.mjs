import { chromium } from "playwright";

const op = process.env.OP_URL ?? "http://localhost:8082";
const providerId = process.env.PROVIDER_ID ?? "2";
const shots = process.env.SHOTS ?? "/work/shots";

const browser = await chromium.launch();
const page = await browser.newPage();
const step = async (name) => {
  await page.screenshot({ path: `${shots}/${name}.png`, fullPage: true });
  console.log(`${name}: ${page.url()}`);
};

try {
  await page.goto(`${op}/login`);
  await page.fill("#username", process.env.OP_USER ?? "admin");
  await page.fill("#password", process.env.OP_PASSWORD);
  await Promise.all([page.waitForNavigation(), page.press("#password", "Enter")]);
  await step("01-openproject-logged-in");

  await page.goto(
    `${op}/oauth_clients/openproject/ensure_connection?integration_id=${providerId}&destination_url=${encodeURIComponent(`${op}/my/page`)}`
  );
  await step("02-xwiki-login");

  await page.fill('input[name="j_username"]', process.env.XWIKI_USER ?? "alice");
  await page.fill('input[name="j_password"]', process.env.XWIKI_PASSWORD);
  await Promise.all([page.waitForNavigation(), page.press('input[name="j_password"]', "Enter")]);
  await step("03-xwiki-consent");

  const accept = page.locator('input[name="consent_accept"]');
  if (await accept.count()) {
    await Promise.all([page.waitForNavigation(), accept.click()]);
  }
  await page.waitForLoadState("networkidle");
  await step("04-back-in-openproject");

  if (!page.url().startsWith(op)) {
    throw new Error(`OAuth flow ended outside OpenProject at ${page.url()}`);
  }
} finally {
  await browser.close();
}
