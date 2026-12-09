import { CampusMap } from "./map.js";

const timeFormat = new Intl.DateTimeFormat("en-US", {
  hour: "numeric",
  minute: "2-digit",
  timeZone: "America/Los_Angeles",
  timeZoneName: "short",
});

const alertMessages = {
  missed_check_in: {
    title: "Missed check-in",
    message: "Isabel missed a check-in during her Bea walk. Please reach out to see if she’s okay.",
  },
  feeling_unsafe: {
    title: "Isabel asked for help",
    message: "Isabel tapped “I feel unsafe” during her Bea walk. Please check in with her.",
  },
};

let preview;

function buildPreview() {
  const dialog = document.createElement("dialog");
  dialog.id = "contact-preview-dialog";
  dialog.className = "contact-preview";
  dialog.setAttribute("aria-labelledby", "contact-preview-title");
  dialog.setAttribute("aria-describedby", "contact-preview-description");
  dialog.innerHTML = `
    <header class="contact-preview-header">
      <div>
        <h2 id="contact-preview-title">Trusted contact view</h2>
        <p id="contact-preview-description">Simulated message</p>
      </div>
      <button type="button" class="contact-close" aria-label="Close trusted contact view" autofocus>×</button>
    </header>
    <div class="contact-phone">
      <div class="contact-phone-top" aria-hidden="true"><span></span></div>
      <div class="contact-thread-header">
        <span class="contact-avatar" aria-hidden="true">B</span>
        <div><strong>Bea</strong><p class="contact-recipient"></p></div>
      </div>
      <section class="contact-thread" aria-label="Text message">
        <div class="contact-message">
          <p class="contact-alert-type"></p>
          <p class="contact-alert-body"></p>
          <div class="contact-spot">
            <span>Last shared location</span>
            <strong class="contact-spot-name"></strong>
            <time class="contact-time"></time>
          </div>
          <button type="button" class="contact-map-link">View last location</button>
        </div>
      </section>
      <section class="contact-map-pane" aria-labelledby="contact-map-heading" hidden>
        <button type="button" class="contact-back">Back to message</button>
        <h3 id="contact-map-heading" tabindex="-1">Last shared location</h3>
        <p class="contact-map-place"></p>
        <canvas class="contact-map" role="img"></canvas>
        <p class="contact-map-caption"><span aria-hidden="true">!</span> Simulated alert location</p>
        <p class="contact-destination"></p>
      </section>
    </div>`;
  document.body.append(dialog);

  const find = selector => dialog.querySelector(selector);
  const close = find(".contact-close");
  const message = find(".contact-thread");
  const pane = find(".contact-map-pane");
  const mapButton = find(".contact-map-link");
  const canvas = find(".contact-map");
  const map = new CampusMap(canvas, () => {});
  const state = { dialog, find, message, pane, mapButton, canvas, map, close, returnFocus: null };

  close.addEventListener("click", () => dialog.close());
  mapButton.addEventListener("click", () => {
    message.hidden = true;
    pane.hidden = false;
    map.draw();
    find("#contact-map-heading").focus();
  });
  find(".contact-back").addEventListener("click", () => {
    pane.hidden = true;
    message.hidden = false;
    mapButton.focus();
  });
  dialog.addEventListener("close", () => {
    if (state.returnFocus?.isConnected) state.returnFocus.focus();
    state.returnFocus = null;
  });
  return state;
}

function mapPoint(value) {
  return Array.isArray(value) && value.length === 2 && value.every(Number.isFinite);
}

export function showContactPreview({ alert, walk, locationName, destinationName } = {}) {
  if (alert?.kind !== "contact") return;
  preview ??= buildPreview();
  const { dialog, find, message, pane, mapButton, canvas, map, close } = preview;
  if (!dialog.open) preview.returnFocus = document.activeElement;

  const recipient = alert.recipient || walk?.contact_name || "trusted contact";
  const copy = alertMessages[alert.reason] ?? alertMessages.missed_check_in;
  const point = mapPoint(alert.point) ? alert.point : null;
  const place = locationName || "Along the campus walk";
  const at = Number.isFinite(alert.at) ? new Date(alert.at * 1000) : null;
  const time = find(".contact-time");

  find(".contact-recipient").textContent = "To " + recipient;
  find(".contact-alert-type").textContent = copy.title;
  find(".contact-alert-body").textContent = copy.message;
  find(".contact-spot > span").textContent = point ? "Last shared location" : "Alert time · Location omitted";
  find(".contact-spot-name").textContent = place;
  find(".contact-spot-name").hidden = !point;
  if (at && Number.isFinite(at.getTime())) {
    time.dateTime = at.toISOString();
    time.textContent = timeFormat.format(at);
  } else {
    time.removeAttribute("datetime");
    time.textContent = "Time unavailable";
  }

  const route = walk?.route;
  const path = Array.isArray(route?.path) ? route.path.filter(mapPoint) : [];
  find(".contact-map-place").textContent = place;
  find(".contact-destination").textContent = destinationName ? "Walking to " + destinationName : "";
  canvas.setAttribute("aria-label", "Campus route diagram showing the simulated last location near " + place);
  mapButton.hidden = !point;
  map.update({
    route: path.length > 1 ? { ...route, path, flags: route.flags ?? [], segments: route.segments ?? [] } : null,
    walk: point ? { status: "ended", alerts: [{ kind: "contact", point }] } : null,
  });

  message.hidden = false;
  pane.hidden = true;
  if (!dialog.open) dialog.showModal();
  close.focus();
}
