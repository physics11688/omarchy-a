(() => {
  const key = "ipadLinuxPlaybackStop";
  if (typeof globalThis[key] === "function") { globalThis[key](); return; }
  const host = document.createElement("div");
  host.style.cssText = "position:fixed;top:12px;right:12px;z-index:2147483647;color-scheme:dark";
  const root = host.attachShadow({mode: "closed"});
  const css = document.createElement("style");
  css.textContent = ":host{font:14px/1.5 system-ui;color:#eaf7ff}section{padding:12px;background:#102231f5;border-radius:14px;max-width:80vw}div{white-space:pre-line;font-variant-numeric:tabular-nums;margin:6px 0}button{font:inherit;min-height:44px;margin:2px;padding:4px 10px;border:0;border-radius:8px;background:#95e6d3;color:#102231}";
  const panel = document.createElement("section");
  const info = document.createElement("div");
  const effect = document.createElement("style");
  effect.textContent = "#cinematics, #cinematics-container { display:none!important }";
  root.append(css, panel);
  panel.append("再生チェック　区間平均", info);
  function button(label, fn) {
    const b = document.createElement("button");
    b.textContent = label;
    b.onclick = fn;
    panel.append(b);
    return b;
  }
  let video, base, source, mode, path, speed;
  function reset() { base = null; }
  function mount() { (document.fullscreenElement || document.body).append(host); reset(); }
  function update() {
    if (document.hidden) { reset(); return; }
    const player = document.querySelector("#movie_player");
    const active = player?.querySelector("video.html5-main-video") || document.querySelector("video");
    if (!active || active.paused || active.seeking || active.ended || player?.classList.contains("ad-showing")) {
      reset(); info.textContent = "動画の再生を待っています"; return;
    }
    if (!active.getVideoPlaybackQuality) { info.textContent = "このブラウザでは計測できません"; return; }
    const quality = active.getVideoPlaybackQuality();
    const now = performance.now();
    const size = active.videoWidth + "×" + active.videoHeight;
    const current = {time: now, total: quality.totalVideoFrames, dropped: quality.droppedVideoFrames};
    if (video !== active) {
      video?.removeEventListener("seeking", reset);
      video?.removeEventListener("pause", reset);
      video = active;
      video.addEventListener("seeking", reset);
      video.addEventListener("pause", reset);
      reset();
    }
    if (!base || speed !== video.playbackRate || source !== video.currentSrc || mode !== size || path !== location.href ||
        current.total < base.total || current.dropped < base.dropped) {
      base = current; speed = video.playbackRate; source = video.currentSrc; mode = size; path = location.href;
    }
    const seconds = (now - base.time) / 1000;
    const total = current.total - base.total;
    const dropped = current.dropped - base.dropped;
    let buffer = 0;
    const ranges = video.buffered;
    for (let i = 0; i < ranges.length; i++)
      if (ranges.start(i) <= video.currentTime && video.currentTime < ranges.end(i))
        buffer = ranges.end(i) - video.currentTime;
    const hint = seconds < 10 ? "計測中" :
      !total || dropped > total ? "フレーム統計を確認" :
      buffer < 1 ? "先読みが少ないため回線を確認" :
      dropped / total >= 0.02 ? "画質を一段下げて再計測" : "コマ落ち 2% 未満";
    const rate = seconds && total && dropped <= total ? ((total - dropped) / seconds).toFixed(1) : "–";
    const loss = total && dropped <= total ? (100 * dropped / total).toFixed(2) + "%" : "–";
    info.textContent = size + "　" + seconds.toFixed(0) + " 秒　" + video.playbackRate + "倍速\n" +
      "表示推定 " + rate + " fps　先読み " + buffer.toFixed(1) + " 秒\n" +
      "コマ落ち " + dropped + " / " + total + "　" + loss + "\n" + hint;
  }
  const toggle = button("背景を隠す", () => {
    if (effect.isConnected) effect.remove();
    else if (document.querySelector("#cinematics, #cinematics-container")) document.head.append(effect);
    else { toggle.textContent = "背景なし"; return; }
    toggle.textContent = effect.isConnected ? "背景を戻す" : "背景を隠す";
    reset(); update();
  });
  button("再計測", () => { reset(); update(); });
  function stop() {
    clearInterval(timer);
    video?.removeEventListener("seeking", reset);
    video?.removeEventListener("pause", reset);
    document.removeEventListener("fullscreenchange", mount);
    document.removeEventListener("visibilitychange", reset);
    window.removeEventListener("pagehide", stop);
    effect.remove(); host.remove(); delete globalThis[key];
  }
  button("閉じる", stop);
  globalThis[key] = stop;
  const timer = setInterval(update, 1000);
  document.addEventListener("fullscreenchange", mount);
  document.addEventListener("visibilitychange", reset);
  window.addEventListener("pagehide", stop);
  mount(); update();
})();
