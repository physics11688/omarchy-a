browser.action.onClicked.addListener(async tab => {
  try {
    const url = new URL(tab.url);
    if (url.protocol !== "https:" || !["www.youtube.com", "m.youtube.com", "youtube.com"].includes(url.hostname))
      throw new Error("YouTube の動画ページを開いてください");
    await browser.scripting.executeScript({target: {tabId: tab.id}, files: ["measure.js"]});
    await browser.action.setBadgeText({tabId: tab.id, text: ""});
    await browser.action.setTitle({tabId: tab.id, title: browser.runtime.getManifest().action.default_title});
  } catch (error) {
    await browser.action.setBadgeText({tabId: tab.id, text: "!"});
    await browser.action.setTitle({tabId: tab.id, title: String(error.message)});
  }
});
