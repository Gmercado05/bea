import { CampusMap } from "./map.js";
import { showContactPreview } from "./contact-preview.js";
import { showCampusPreview } from "./campus-preview.js";

const icons = {
  route: '<circle cx="6" cy="18" r="2"/><path d="M8 18h7a3 3 0 0 0 0-6H9a3 3 0 0 1 0-6h7"/><circle cx="18" cy="6" r="2"/>',
  flag: '<path d="M5 21V4m0 1c5-4 9 4 14 0v10c-5 4-9-4-14 0"/>',
  shield: '<path d="M12 22s7-3 7-9V6l-7-3-7 3v7c0 6 7 9 7 9Z"/><path d="m9 12 2 2 4-4"/>',
  reset: '<path d="M4 11a8 8 0 1 1 2 6M4 5v6h6"/>',
  moon: '<path d="M21 13a9 9 0 0 1-10-10 9 9 0 1 0 10 10Z"/>',
  swap: '<path d="M8 18V5m-3 3 3-3 3 3m5-2v13m-3-3 3 3 3-3"/>',
  walk: '<circle cx="13" cy="4.5" r="2"/><path d="m7 22 3-5 1-5m5 10-2-5-3-3 1-6 4 4h3m-7-4-5 3-2 4"/>',
  plus: '<path d="M12 5v14m-7-7h14"/>',
  map: '<path d="m3 6 6-3 6 3 6-3v15l-6 3-6-3-6 3V6Zm6-3v15m6-12v15"/>',
  target: '<circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/><path d="M12 3v3m0 12v3M3 12h3m12 0h3"/>',
  layers: '<path d="m12 3 9 5-9 5-9-5 9-5Zm-9 9 9 5 9-5m-18 4 9 5 9-5"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>',
  contact: '<circle cx="12" cy="8" r="3"/><path d="M5 21v-2a5 5 0 0 1 5-5h4a5 5 0 0 1 5 5v2"/>',
  clock: '<circle cx="12" cy="12" r="8"/><path d="M12 7v5l3 2"/>',
};

const $ = id => document.getElementById(id);
const escapeHtml = value => String(value).replace(/[&<>"']/g, character =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[character]);
const icon = name => '<span class="icon" aria-hidden="true">' + svg(name) + '</span>';
const TIMES = { 1: "1:00 AM", 21: "9:00 PM", 23: "11:02 PM" };
const MODES = { flagged: "Flagged zones", timed: "Every 3 minutes", off: "Check-ins off" };
const REPORT_DEFAULTS = { segment: "campus_walkway", category: "streetlight_outage", reporter: "isabel" };

const state = {
  view: "plan",
  catalog: null,
  routes: [],
  reports: [],
  selected: null,
  reportId: null,
  reportImpact: null,
  markers: true,
  walk: null,
  hour: 23,
};
let routeRequest = 0;
let mutation = false;
let polling = false;
let walkRevision = 0;
let walkRenderKey = "";
let walkRequestError = false;
let playingWalk = false;

function svg(name) {
  return '<svg viewBox="0 0 24 24" fill="none" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' + icons[name] + '</svg>';
}
document.querySelectorAll("[data-icon]").forEach(element => {
  element.innerHTML = svg(element.dataset.icon);
});

const map = new CampusMap($("campus-map"), reportId => {
  state.reportId = reportId;
  state.markers = true;
  renderReports();
  renderMap();
});

function isWalking() {
  return ["walking", "check_in"].includes(state.walk?.status);
}

async function request(path, data) {
  const options = data === undefined ? {} : {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(data),
  };
  const response = await fetch(path, options);
  if (response.status === 204) return null;
  const result = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(result.error || "Bea couldn’t complete that request. Try again.");
  return result;
}

function tell(message) {
  $("announcements").textContent = message;
}

function showError(error, target = $("error")) {
  target.hidden = !error;
  target.textContent = error?.message || "";
}

function populate(select, entries) {
  select.replaceChildren(...entries.map(([value, label]) => new Option(label, value)));
}

function updatePlaceChoices() {
  for (const [own, other] of [["origin", "destination"], ["destination", "origin"]]) {
    for (const option of $(own).options) option.disabled = option.value === $(other).value;
  }
}

function setView(view, focus = false) {
  if (view === "walk" && !state.walk) return;
  state.view = view;
  if (view !== "walk") setWalkPlayback(false);
  state.reportId = null;
  for (const name of ["plan", "walk", "reports"]) {
    $(name + "-panel").hidden = view !== name;
  }
  document.querySelectorAll("[data-nav]").forEach(button => {
    if (button.dataset.view === "walk") button.hidden = !state.walk;
    if (button.dataset.view === view) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });
  const titles = {
    plan: ["UC Riverside · After dark", "Know before <em>you go.</em>", "Compare after-dark routes and stay connected on the walk home."],
    walk: ["UC Riverside · Walk session", "On your <em>way.</em>", "Follow your route and stay in touch with your trusted contact."],
    reports: ["UC Riverside · Community", "Help the <em>next walker.</em>", "See what’s been reported and share what you notice on your walk."],
  };
  $("eyebrow").textContent = titles[view][0];
  $("page-title").innerHTML = titles[view][1];
  $("page-description").textContent = titles[view][2];
  $("scenario").hidden = view !== "plan";
  if (view === "walk") renderWalk();
  if (view === "reports") renderReports();
  renderMap();
  if (focus) {
    $("page-title").tabIndex = -1;
    $("page-title").focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }
}

function selectedRoute() {
  return state.routes.find(route => route.id === state.selected);
}

let lastLiveMapState = null;

function routeSections(route) {
  const total = route.segments.reduce((sum, id) => sum + state.catalog.segments[id].minutes, 0);
  let elapsed = 0;
  return route.segments.map(id => {
    const start = elapsed / total;
    elapsed += state.catalog.segments[id].minutes;
    return { id, start, end: Math.min(1, elapsed / total) };
  });
}

function syncLiveRoute(origin, destination, route, walk) {
  const bridge = window.webkit?.messageHandlers?.setLiveRoute;
  if (!bridge || !route || !origin || !destination || origin === destination) return;
  const progress = walk && walk.status !== "ended" ? walk.prompt?.progress ?? walk.progress : null;
  const sections = routeSections(route);
  const flagged = sections.filter(section => route.flags.includes(section.id));
  const sectionsById = new Map(sections.map(section => [section.id, section]));
  const reports = state.reports.flatMap(report => {
    const section = sectionsById.get(report.segment_id);
    if (!section) return [];
    return [{
      id: report.id, label: report.label, verified: report.verified, count: report.count,
      progress: (section.start + section.end) / 2,
    }];
  });
  const update = {
    origin, destination, segments: route.segments, routeName: route.name, progress,
    incidentProgress: flagged[0]?.start ?? 0.55,
    flagged: flagged.map(({ start, end }) => ({ start, end })),
    reports, showReports: state.markers, selectedReportID: state.reportId,
  };
  const signature = JSON.stringify(update);
  if (signature === lastLiveMapState) return;
  bridge.postMessage(update);
  lastLiveMapState = signature;
}

function renderMap() {
  const walk = state.view === "walk" ? state.walk : null;
  const inPlan = state.view === "plan";
  const route = walk?.route || (inPlan ? selectedRoute() : null);
  const origin = walk?.origin || (inPlan && $("origin").value);
  const destination = walk?.destination || (inPlan && $("destination").value);
  const focusedReport = state.view === "reports" && state.reports.find(item => item.id === state.reportId);
  const reportRoute = focusedReport && state.routes.find(candidate => candidate.segments.includes(focusedReport.segment_id));
  const liveWalk = walk || (state.view === "reports" && !reportRoute && isWalking() ? state.walk : null);
  const liveOrigin = liveWalk?.origin || $("origin").value;
  const liveDestination = liveWalk?.destination || $("destination").value;
  syncLiveRoute(liveOrigin, liveDestination, liveWalk?.route || reportRoute || selectedRoute(), liveWalk);
  const report = state.markers && state.reports.find(item => item.id === state.reportId);
  $("map-tooltip").hidden = !report;
  $("map-tooltip").textContent = report
    ? report.label + " · " + report.segment_name + " · " + (report.verified ? "Verified" : "Unconfirmed")
    : "";
  $("toggle-markers").setAttribute("aria-pressed", String(state.markers));
  $("report-layer").checked = state.markers;
  $("map-legend").children[0].hidden = !route;
  $("map-legend").children[1].hidden = !inPlan || state.routes.length < 2;
  $("map-legend").children[2].hidden = !state.markers;
  $("map-legend").children[3].hidden = !route?.flags.length;
  map.update({
    catalog: state.catalog,
    origin,
    destination,
    routes: inPlan ? state.routes : [],
    route,
    reports: state.markers ? state.reports : [],
    reportId: state.reportId,
    walk,
  });
  $("conditions").hidden = !inPlan || !route;
  if (inPlan && route) {
    $("conditions").innerHTML = '<h3>Conditions on ' + escapeHtml(route.name) + '</h3><div class="condition-values">' +
      [["Lighting", route.lighting + "/100"], ["Foot traffic", route.foot_traffic + "/100"],
        ["Open businesses", route.open_businesses], ["Flagged stretches", route.flags.length]]
        .map(([label, value]) => "<div><span>" + label + "</span><strong>" + value + "</strong></div>").join("") +
      '</div>' + conditionBreakdown(route);
  }
}

function conditionBreakdown(route) {
  const stretches = route.segment_conditions || [];
  const flagged = stretches.filter(segment => route.flags.includes(segment.id));
  if (!flagged.length) return "";
  const rows = flagged.map(segment => {
    const name = escapeHtml(state.catalog.segments[segment.id].name);
    const cause = segment.verified_reports
      ? segment.verified_reports + (segment.verified_reports === 1 ? " verified demo concern" : " verified demo concerns")
      : "low sample conditions";
    return '<li>' + name + ' · ' + segment.score + '/100 · ' + cause + '</li>';
  });
  return '<details class="condition-breakdown"><summary>Why these stretches are flagged</summary><ul>' + rows.join("") + '</ul></details>';
}

function routeButton(route) {
  const status = route.recommended ? "Recommended" : route.quickest ? "Quickest" : "Alternate";
  const pressed = route.id === state.selected;
  return '<button type="button" class="route-card" aria-pressed="' + pressed + '" data-route="' + escapeHtml(route.id) +
    '"><span class="route-line"><span class="route-radio"></span><strong class="route-name">' + escapeHtml(route.name) +
    '</strong><span class="route-minutes">' + route.minutes + ' min<span class="route-time-demo"> sample</span></span></span><span class="route-detail">' +
    '<span class="' + (route.recommended ? 'route-recommended' : '') + '">' + status + '</span><span aria-hidden="true">·</span>' +
    '<span class="score">' + route.score + '/100 demo conditions</span></span></button>';
}

function renderRoutes() {
  $("route-count").textContent = state.routes.length ? state.routes.length + " found" : "";
  $("route-options").innerHTML = state.routes.length
    ? state.routes.map(routeButton).join("")
    : '<p class="muted loading">No routes are available.</p>';
  $("walk-setup").disabled = !selectedRoute();
  $("walk-setup").innerHTML = icon("walk") + (isWalking() ? " Resume active walk" : " Start walk");
  renderMap();
}

async function loadRoutes() {
  const revision = ++routeRequest;
  const origin = $("origin").value;
  const destination = $("destination").value;
  const query = new URLSearchParams({ origin, destination, hour: state.hour });
  $("walk-setup").disabled = true;
  try {
    const { routes } = await request("/api/routes?" + query);
    if (revision !== routeRequest) return;
    state.routes = routes;
    if (!selectedRoute()) state.selected = routes[0]?.id ?? null;
    renderRoutes();
  } catch (error) {
    if (revision !== routeRequest) return;
    state.routes = [];
    state.selected = null;
    renderRoutes();
    showError(error);
  }
}

function formatDuration(seconds) {
  const whole = Math.max(0, Math.floor(seconds));
  return Math.floor(whole / 60) + ":" + String(whole % 60).padStart(2, "0");
}

function renderReports() {
  $("report-count").textContent = state.reports.length + " active";
  const example = state.reports.find(report => report.segment_id === "university_east" && report.category === "streetlight_outage");
  $("outage-example").hidden = !example || example.verified;
  renderReportImpact();
  const card = report => {
    const evidence = report.verified ? report.count + " independent reports" : report.count + " of 3 to verify";
    const hours = Math.max(1, Math.ceil((report.expires_at * 1000 - Date.now()) / 3600000));
    return '<button type="button" class="report-card" data-report="' + escapeHtml(report.id) + '" aria-pressed="' +
      (state.reportId === report.id) + '"><span class="report-top"><strong>' + escapeHtml(report.label) +
      '</strong><span class="status-pill' + (report.verified ? ' verified' : '') + '">' + (report.verified ? "Verified" : "Unconfirmed") +
      '</span></span><span class="report-place">' + escapeHtml(report.segment_name) + '</span>' +
      (report.notes[0] ? '<span class="report-note">' + escapeHtml(report.notes[0]) + '</span>' : '') +
      '<span class="report-meta">' + evidence + ' · Next expiry in ' + hours + 'h</span></button>';
  };
  $("report-list").innerHTML = state.reports.map(card).join("") ||
    '<p class="muted">No active reports in this area.</p>';
}

function renderReportImpact() {
  const element = $("report-impact");
  const impact = state.reportImpact;
  element.hidden = !impact;
  if (!impact) return;
  const recommendation = impact.recommended;
  const changed = recommendation && impact.priorRecommendation !== recommendation.id;
  const formerRoute = state.routes.find(route => route.id === impact.priorRecommendation);
  const reason = formerRoute && recommendation && formerRoute.flags.length > recommendation.flags.length
    ? " because it has fewer flagged stretches."
    : " based on the updated route conditions.";
  const result = changed ? "Bea now recommends " + recommendation.name + reason
    : recommendation ? "Bea recommends " + recommendation.name + " for these endpoints." : "";
  element.innerHTML = '<h3>Verified demo report</h3><p>' + escapeHtml(impact.segment) +
    ' is now flagged in route planning.</p>' + impact.changes.map(change =>
      '<p><strong>' + escapeHtml(change.name) + '</strong> · Condition score ' +
      change.before + ' → ' + change.after + '</p>').join("") +
    (result ? '<p>' + escapeHtml(result) + '</p>' : "") +
    (changed ? '<button type="button" class="secondary wide" data-recommend>Use ' +
      escapeHtml(recommendation.name) + '</button>' : '');
}

function selectReport(id) {
  state.reportId = state.reportId === id ? null : id;
  state.markers = true;
  for (const button of $("report-list").querySelectorAll("[data-report]")) {
    button.setAttribute("aria-pressed", String(button.dataset.report === state.reportId));
  }
  renderMap();
}

function renderWalk() {
  const walk = state.walk;
  if (!walk) return;
  const latestAlert = walk.alerts.at(-1);
  const contactAlert = [...walk.alerts].reverse().find(alert => alert.kind === "contact");
  const key = [walk.id, walk.status, walk.last_check_in, walk.alerts.length, walk.seconds_until_check_in === null].join("|");
  const root = $("walk-content");
  if (key !== walkRenderKey) {
    const focused = root.contains(document.activeElement) ? document.activeElement.dataset.action : null;
    walkRenderKey = key;
    const active = isWalking();
    const panelTitle = ({ walking: "Walk in progress", check_in: "Walk in progress", arrived: "You’ve arrived", ended: "Walk ended" })[walk.status];
    const reason = walk.prompt?.segment_id ? state.catalog.segments[walk.prompt.segment_id]?.name : "";
    const button = (action, text, classes) => '<button type="button" class="' + classes + '" data-action="' + action + '">' + text + '</button>';
    let checkIn = "";
    if (walk.prompt) {
      checkIn = '<div class="walk-message prompt"><h3>Are you okay?</h3><p>' +
        (reason ? "You’re on a flagged stretch near " + escapeHtml(reason) + "." : "It’s time for your scheduled check-in.") +
        ' Reply within <strong id="check-timer"></strong>.</p>' +
        button("okay", "I’m okay", "primary wide") + '</div>';
    } else if (active) {
      let detail = walk.mode === "off" ? "Automatic check-ins are off for this walk." : "No more automatic check-ins on this route.";
      if (walk.seconds_until_check_in !== null) {
        const ahead = walk.upcoming_flag && state.catalog.segments[walk.upcoming_flag]?.name;
        detail = (ahead ? "Flagged stretch ahead at " + escapeHtml(ahead) + ". " : "") +
          'Next check-in in <strong id="check-timer"></strong>.';
      }
      checkIn = '<div class="walk-message"><h3>' + (walk.last_check_in ? "Check-in confirmed" : "Walk check-ins") +
        '</h3><p>' + detail + '</p></div>';
    }
    const alert = latestAlert ? '<div class="alert-preview"><h3>' +
      (latestAlert.kind === "contact" ? "Simulated alert to " + escapeHtml(latestAlert.recipient) : "Simulated call to 911") +
      '</h3><p>' + escapeHtml(latestAlert.message) + '</p>' +
      (contactAlert ? button("contact-preview", "View trusted contact message", "secondary wide") : "") +
      (walk.alerts.length > 1 ? '<p class="alert-location">' + walk.alerts.length + ' simulated alerts in this walk</p>' : '') +
      '</div>' : '';
    const advance = walk.prompt ? "Simulate missed check-in" : walk.seconds_until_check_in === null ? "Simulate arrival" : "Advance to check-in";
    root.innerHTML =
      '<div class="panel-head"><h2 id="walk-title" tabindex="-1">' + panelTitle + '</h2></div><div class="walk-summary"><strong>' +
      escapeHtml(walk.route.name) + '</strong><p class="muted">To ' + escapeHtml(state.catalog.nodes[walk.destination].name) +
      '</p></div><div class="walk-progress-label"><span>Walk progress</span><strong id="progress-percent"></strong></div>' +
      '<progress id="walk-progress" max="1" aria-label="Walk progress"></progress>' +
      '<div class="walk-meta"><span>' + icon("contact") + " " + escapeHtml(walk.contact_name) + '</span><span>' +
      icon("clock") + " " + MODES[walk.mode] + '</span></div>' + checkIn + alert +
      (active ? '<div class="walk-actions">' + button("unsafe", "I feel unsafe", "danger") +
         button("emergency", "Simulate 911 call", "secondary") + button("arrive", "I’ve arrived", "secondary wide") + '</div>' +
         '<div class="presenter"><h3>Demo controls</h3><p>Play at demo speed or skip ahead.</p>' +
         (walk.prompt ? "" : button("playback", "Play demo walk", "secondary wide")) +
         button("advance", advance, "secondary wide") + '</div>' + button("end", "End walk", "exit-link")
       : '<div class="walk-actions">' +
         (walk.status === "arrived" ? button("report-after-walk", "Report a concern from this walk", "primary wide") : "") +
         button("plan", "Plan another walk", "secondary wide") + '</div>');
    if (focused) {
      (root.querySelector('[data-action="' + focused + '"]') || $("walk-title")).focus({ preventScroll: true });
    }
  }
  updatePlaybackButton();
  const progress = walk.prompt?.progress ?? walk.progress;
  $("walk-progress").value = progress;
  $("progress-percent").textContent = Math.round(progress * 100) + "%";
  if ($("check-timer")) {
    $("check-timer").textContent = formatDuration(walk.prompt?.seconds_remaining ?? walk.seconds_until_check_in);
  }
}

function updatePlaybackButton() {
  const button = $("walk-content").querySelector('[data-action="playback"]');
  if (!button) return;
  button.textContent = playingWalk ? "Pause demo playback" : "Play demo walk";
  button.setAttribute("aria-pressed", String(playingWalk));
}

function setWalkPlayback(playing) {
  playingWalk = playing;
  updatePlaybackButton();
}

function setWalk(walk) {
  const before = state.walk;
  state.walk = walk;
  if (walk?.status !== "walking") setWalkPlayback(false);
  document.querySelector('[data-nav][data-view="walk"]').hidden = !walk;
  if (walk?.status === "check_in" && before?.status !== "check_in") tell("Bea is checking in. Are you okay?");
  if (walk?.alerts.length > (before?.alerts.length || 0)) tell(walk.alerts.at(-1).message);
  if (walk?.status === "arrived" && before?.status !== "arrived") tell("You’ve arrived.");
  if (state.view === "walk" && walk) renderWalk();
  if (state.view === "plan") {
    $("walk-setup").innerHTML = icon("walk") + (isWalking() ? " Resume active walk" : " Start walk");
  }
  renderMap();
}

function refreshHints() {
  const route = selectedRoute();
  const mode = $("mode").value;
  $("mode-hint").textContent = {
    flagged: route?.flags.length ? "Bea checks in as you enter a flagged stretch." : "This route has no flagged stretches. Choose throughout the walk to try a timed check-in.",
    timed: "Bea checks in every 3 simulated minutes while there’s time to respond.",
    off: "You can still use “I feel unsafe” to alert your contact.",
  }[mode];
  const hours = state.catalog.categories[$("report-category").value].hours;
  $("report-hint").textContent = "Reports expire after " + hours + " hours. Three independent demo reporters verify a concern.";
}

function openDialog(id) {
  const dialog = $(id);
  showError(null);
  const error = dialog.querySelector(".dialog-error");
  if (error) showError(null, error);
  dialog.showModal();
}

async function submit(form, task) {
  if (mutation) return;
  mutation = true;
  walkRevision++;
  const button = form?.querySelector('[type="submit"]');
  const error = form?.querySelector(".dialog-error") || $("error");
  showError(null, error);
  if (button) button.disabled = true;
  try {
    await task();
  } catch (cause) {
    showError(cause, error);
  } finally {
    mutation = false;
    if (button) button.disabled = false;
  }
}

async function loadReports() {
  const { reports } = await request("/api/reports");
  state.reports = reports;
  if (!reports.some(report => report.id === state.reportId)) state.reportId = null;
  renderReports();
}

async function refreshWalk() {
  if (!isWalking() || mutation || polling || document.hidden) return;
  polling = true;
  const revision = walkRevision;
  try {
    const { walk } = playingWalk
      ? await request("/api/walk/action", { action: "step" })
      : await request("/api/walk");
    if (revision !== walkRevision) return;
    if (walkRequestError) showError(null);
    walkRequestError = false;
    if (walk) setWalk(walk);
    else {
      setWalk(null);
      if (state.view === "walk") setView("plan");
      await Promise.all([loadReports(), loadRoutes()]);
      renderMap();
    }
  } catch (error) {
    if (revision === walkRevision) {
      walkRequestError = true;
      setWalkPlayback(false);
      showError(error);
    }
  } finally {
    polling = false;
  }
}

function restorePlanner() {
  $("origin").value = state.catalog.default_origin;
  $("destination").value = state.catalog.default_destination;
  state.hour = state.catalog.default_hour;
  state.selected = null;
  state.markers = true;
  $("scenario-time").textContent = scenarioTime(state.hour);
  updatePlaceChoices();
}

function bindEvents() {
  document.querySelectorAll("button[data-view]").forEach(button => button.addEventListener("click", () => {
    showError(null);
    setView(button.dataset.view, true);
  }));
  document.querySelectorAll("[data-close]").forEach(button => button.addEventListener("click", () => button.closest("dialog").close()));
  const replan = () => {
    showError(null);
    state.reportImpact = null;
    state.selected = null;
    updatePlaceChoices();
    loadRoutes();
  };
  $("origin").addEventListener("change", replan);
  $("destination").addEventListener("change", replan);
  $("swap").addEventListener("click", () => {
    const origin = $("origin").value;
    $("origin").value = $("destination").value;
    $("destination").value = origin;
    replan();
  });
  $("route-options").addEventListener("click", event => {
    const route = event.target.closest("[data-route]");
    if (!route) return;
    state.selected = route.dataset.route;
    for (const card of $("route-options").children) card.setAttribute("aria-pressed", String(card === route));
    renderMap();
  });
  $("report-list").addEventListener("click", event => {
    const button = event.target.closest("[data-report]");
    if (button) selectReport(button.dataset.report);
  });
  $("toggle-markers").addEventListener("click", () => {
    state.markers = !state.markers;
    renderMap();
  });
  $("report-layer").addEventListener("change", event => {
    state.markers = event.target.checked;
    renderMap();
  });
  $("campus-preview").addEventListener("click", () => showCampusPreview(state.reports, state.catalog));
  $("report-impact").addEventListener("click", event => {
    if (!event.target.closest("[data-recommend]") || !state.reportImpact?.recommended) return;
    state.selected = state.reportImpact.recommended.id;
    setView("plan", true);
    renderRoutes();
  });
  const zoom = factor => {
    const current = map.setZoom(factor);
    $("zoom-in").disabled = current >= 1.95;
    $("zoom-out").disabled = current <= 1;
  };
  $("zoom-in").addEventListener("click", () => zoom(1.25));
  $("zoom-out").addEventListener("click", () => zoom(.8));
  $("zoom-reset").addEventListener("click", () => zoom(0));
  zoom(0);

  $("walk-setup").addEventListener("click", () => {
    if (isWalking()) {
      setView("walk", true);
      return;
    }
    const route = selectedRoute();
    if (!route) return;
    $("mode").value = "flagged";
    $("share-location").checked = true;
    $("setup-summary").textContent = route.name + " · " + route.minutes + " min";
    refreshHints();
    openDialog("setup-dialog");
  });
  $("mode").addEventListener("change", refreshHints);
  $("setup-form").addEventListener("submit", event => {
    event.preventDefault();
    const form = event.currentTarget;
    submit(form, async () => {
      const { walk } = await request("/api/walk", {
        origin: $("origin").value, destination: $("destination").value, route_id: state.selected,
        mode: $("mode").value, contact: $("contact").value, hour: state.hour,
        share_location: $("share-location").checked,
      });
      $("setup-dialog").close();
      setWalk(walk);
      setView("walk", true);
    });
  });
  $("walk-content").addEventListener("click", event => {
    const action = event.target.closest("[data-action]")?.dataset.action;
    if (!action) return;
    if (action === "plan") return setView("plan", true);
    if (action === "playback" && state.walk?.status === "walking") {
      setWalkPlayback(!playingWalk);
      if (playingWalk) refreshWalk();
      return;
    }
    setWalkPlayback(false);
    if (action === "contact-preview") {
      const walk = state.walk;
      const alert = [...walk.alerts].reverse().find(candidate => candidate.kind === "contact");
      if (alert) showContactPreview({
        alert, walk,
        locationName: alert.location_name || (alert.point ? walk.route.name : null),
        destinationName: state.catalog.nodes[walk.destination].name,
      });
      return;
    }
    if (action === "report-after-walk") {
      const route = state.walk.route;
      setView("reports", true);
      showReportForm(route.flags[0] || route.segments.at(-1), "poor_lighting");
      return;
    }
    submit(null, async () => {
      const { walk } = await request("/api/walk/action", { action });
      setWalk(walk);
    });
  });
  $("new-report").addEventListener("click", () => showReportForm());
  $("outage-example").addEventListener("click", () => showReportForm("university_east", "streetlight_outage"));
  $("verify-campus").addEventListener("click", () => {
    $("verification-form").reset();
    $("verification-email").value = state.catalog.demo_student_email;
    $("verification-inbox").hidden = true;
    $("verification-code-step").hidden = true;
    $("verification-code").disabled = true;
    openDialog("verification-dialog");
  });
  $("generate-code").addEventListener("click", () => {
    submit($("verification-form"), async () => {
      const { preview_code } = await request("/api/demo/verification/start", { email: $("verification-email").value });
      $("verification-inbox").textContent = "Demo inbox · " + preview_code;
      $("verification-inbox").hidden = false;
      $("verification-code-step").hidden = false;
      $("verification-code").disabled = false;
      $("verification-code").value = "";
      $("verification-code").focus();
    });
  });
  $("verification-form").addEventListener("submit", event => {
    event.preventDefault();
    submit(event.currentTarget, async () => {
      const { id, name } = await request("/api/demo/verification/confirm", { code: $("verification-code").value });
      state.catalog.reporters[id] = name;
      populateReporters();
      $("verification-dialog").close();
      tell(name + " can now submit demo reports.");
    });
  });
  $("report-category").addEventListener("change", refreshHints);
  $("report-form").addEventListener("submit", event => {
    event.preventDefault();
    const form = event.currentTarget;
    submit(form, async () => {
      const priorRoutes = state.routes;
      const { report } = await request("/api/reports", Object.fromEntries(new FormData(form)));
      const previousReport = state.reports.find(candidate => candidate.id === report.id);
      state.reportImpact = null;
      $("report-dialog").close();
      state.reportId = report.id;
      state.markers = true;
      tell(report.verified ? "Report saved. This concern is verified." : "Report saved for community review.");
      try {
        await loadReports();
        await loadRoutes();
        if (report.verified && !previousReport?.verified) {
          state.reportImpact = {
            segment: report.segment_name,
            priorRecommendation: priorRoutes.find(route => route.recommended)?.id,
            recommended: state.routes.find(route => route.recommended),
            changes: priorRoutes.flatMap(before => {
              const after = state.routes.find(route => route.id === before.id);
              return after && after.score !== before.score ? [{ name: after.name, before: before.score, after: after.score }] : [];
            }),
          };
          renderReportImpact();
        }
      } catch (error) {
        showError(error);
      }
    });
  });
  $("scenario").addEventListener("click", () => {
    $("hour").value = state.hour;
    openDialog("time-dialog");
  });
  $("time-form").addEventListener("submit", event => {
    event.preventDefault();
    state.reportImpact = null;
    state.hour = Number($("hour").value);
    $("scenario-time").textContent = scenarioTime(state.hour);
    $("time-dialog").close();
    loadRoutes();
  });
  $("reset").addEventListener("click", () => openDialog("reset-dialog"));
  $("reset-form").addEventListener("submit", event => {
    event.preventDefault();
    submit(event.currentTarget, async () => {
      await request("/api/reset", {});
      $("reset-dialog").close();
      walkRenderKey = "";
      state.reportImpact = null;
      delete state.catalog.reporters.demo_student;
      populateReporters();
      setWalk(null);
      restorePlanner();
      zoom(0);
      setView("plan", true);
      try {
        await loadReports();
        await loadRoutes();
        tell("Demo reset.");
      } catch (error) {
        showError(error);
      }
    });
  });
}

function populateReporters() {
  const reporters = Object.entries(state.catalog.reporters).map(([id, name]) => [id, name + " · verified .edu demo"]);
  populate($("reporter"), reporters);
  $("verify-campus").hidden = Boolean(state.catalog.reporters.demo_student);
}

function showReportForm(segment = REPORT_DEFAULTS.segment, category = REPORT_DEFAULTS.category) {
  $("report-form").reset();
  $("report-segment").value = segment;
  $("report-category").value = category;
  $("reporter").value = state.catalog.reporters.demo_student ? "demo_student" : REPORT_DEFAULTS.reporter;
  refreshHints();
  openDialog("report-dialog");
}

function scenarioTime(hour) {
  return TIMES[hour] || (hour % 12 || 12) + ":00 " + (hour < 12 ? "AM" : "PM");
}

async function start() {
  const [catalog, { walk }] = await Promise.all([request("/api/catalog"), request("/api/walk")]);
  state.catalog = catalog;
  state.walk = walk;
  const places = catalog.places.map(id => [id, catalog.nodes[id].name]);
  populate($("origin"), places);
  populate($("destination"), places);
  populate($("contact"), Object.entries(catalog.contacts));
  $("contact").value = "maria";
  populateReporters();
  populate($("hour"), Array.from({ length: 24 }, (_, hour) => [hour, scenarioTime(hour)]));
  populate($("report-segment"), Object.entries(catalog.segments).map(([id, segment]) => [id, segment.name]).sort((a, b) => a[1].localeCompare(b[1])));
  populate($("report-category"), Object.entries(catalog.categories).map(([id, category]) => [id, category.label]));
  restorePlanner();
  bindEvents();
  setView(isWalking() ? "walk" : "plan");
  await Promise.all([loadReports(), loadRoutes()]);
  renderMap();
  setInterval(refreshWalk, 1000);
}

start().catch(error => showError(error));
