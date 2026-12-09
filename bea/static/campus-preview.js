import { CampusMap } from "./map.js";

const FILTERS = {
  all: () => true,
  verified: report => report.verified,
  outages: report => report.category === "streetlight_outage",
};

let preview;

function anonymousReport(report, index) {
  return {
    id: report.id ?? String(index),
    segment_id: report.segment_id ?? report.segment_name,
    segment_name: report.segment_name,
    category: report.category,
    label: report.label,
    count: report.count,
    verified: report.verified,
    expires_at: report.expires_at,
    point: report.point,
  };
}

function reportRow(report, onSelect) {
  const row = document.createElement("button");
  row.type = "button";
  row.className = "campus-report-row";
  row.dataset.report = report.id;
  row.setAttribute("aria-pressed", "false");

  const location = document.createElement("strong");
  location.textContent = report.segment_name;

  const concern = document.createElement("span");
  concern.className = "campus-report-concern";
  concern.textContent = report.label;

  const status = document.createElement("span");
  status.className = report.verified ? "status-pill verified" : "status-pill";
  status.textContent = report.verified ? "Verified" : "Unconfirmed";

  const evidence = document.createElement("small");
  evidence.className = "campus-report-evidence";
  const hours = Math.ceil((report.expires_at * 1000 - Date.now()) / 3600000);
  const nextExpiry = hours > 0 ? "Next expiry in " + hours + " h" : "Next expiry due";
  evidence.textContent = report.count + " independent " + (report.count === 1 ? "report" : "reports") + " · " + nextExpiry;

  row.append(location, status, concern, evidence);
  row.addEventListener("click", () => onSelect(report.id));
  return row;
}

function buildPreview() {
  const dialog = document.createElement("dialog");
  dialog.id = "campus-preview-dialog";
  dialog.className = "campus-preview";
  dialog.setAttribute("aria-labelledby", "campus-preview-title");
  dialog.innerHTML = `
    <div class="campus-preview-heading">
      <div>
        <p class="eyebrow">UC Riverside · Demo data</p>
        <h2 id="campus-preview-title">Campus safety preview</h2>
      </div>
      <button type="button" class="icon-button" aria-label="Close campus preview" data-campus-close>×</button>
    </div>
    <p class="campus-preview-description">See which stretches students flag and where crews could check streetlights.</p>
    <dl class="campus-preview-metrics">
      <div><dt>Active issues</dt><dd data-campus-total>0</dd></div>
      <div><dt>Flagged stretches</dt><dd data-campus-verified>0</dd></div>
      <div><dt>Streetlight outages</dt><dd data-campus-outages>0</dd></div>
    </dl>
    <div class="campus-preview-filters" role="group" aria-label="Filter campus reports">
      <button type="button" data-campus-filter="all" aria-pressed="true">All issues</button>
      <button type="button" data-campus-filter="verified" aria-pressed="false">Verified</button>
      <button type="button" data-campus-filter="outages" aria-pressed="false">Streetlight outages</button>
    </div>
    <div class="campus-preview-grid">
      <figure class="campus-preview-map">
        <canvas role="img" aria-label="Illustrative map of reported campus stretches"></canvas>
        <figcaption class="campus-preview-legend">
          <span><i aria-hidden="true"></i> Verified</span>
          <span><i aria-hidden="true"></i> Unconfirmed</span>
        </figcaption>
      </figure>
      <section class="campus-preview-results" aria-label="Anonymous report groups">
        <p class="campus-preview-count" aria-live="polite"></p>
        <div class="campus-preview-list"></div>
      </section>
    </div>
    <p class="campus-preview-privacy">This demo groups reports by location and condition to protect student privacy.</p>
  `;
  document.body.append(dialog);

  const list = dialog.querySelector(".campus-preview-list");
  const count = dialog.querySelector(".campus-preview-count");
  const buttons = dialog.querySelectorAll("[data-campus-filter]");
  let reports = [];
  let catalog = null;
  let filter = "all";
  let selected = null;
  let visible = [];
  const map = new CampusMap(dialog.querySelector("canvas"), select);

  dialog.querySelector("[data-campus-close]").addEventListener("click", () => dialog.close());
  for (const button of buttons) {
    button.addEventListener("click", () => {
      filter = button.dataset.campusFilter;
      render();
    });
  }

  function select(id) {
    selected = selected === id ? null : id;
    updateSelection();
  }

  function updateSelection() {
    for (const row of list.children) {
      if (row.dataset.report) row.setAttribute("aria-pressed", String(row.dataset.report === selected));
    }
    const mappedReports = visible.filter(report => Boolean(
      report.point?.length === 2 && report.point.every(Number.isFinite),
    ));
    map.update({ catalog, reports: mappedReports, reportId: selected });
  }

  function render() {
    for (const button of buttons) {
      button.setAttribute("aria-pressed", String(button.dataset.campusFilter === filter));
    }
    visible = reports.filter(FILTERS[filter]);
    if (!visible.some(report => report.id === selected)) selected = null;
    count.textContent = visible.length + " " + (visible.length === 1 ? "issue" : "issues");
    if (visible.length) {
      list.replaceChildren(...visible.map(report => reportRow(report, select)));
    } else {
      const empty = document.createElement("p");
      empty.className = "campus-preview-empty";
      empty.textContent = "No active issues match this filter.";
      list.replaceChildren(empty);
    }
    updateSelection();
  }

  return {
    open(reportGroups, campusCatalog) {
      reports = reportGroups.map(anonymousReport);
      catalog = campusCatalog ?? null;
      filter = "all";
      selected = null;
      const flagged = new Set(reports.filter(FILTERS.verified).map(report => report.segment_id));
      dialog.querySelector("[data-campus-total]").textContent = String(reports.length);
      dialog.querySelector("[data-campus-verified]").textContent = String(flagged.size);
      dialog.querySelector("[data-campus-outages]").textContent = String(reports.filter(FILTERS.outages).length);
      if (!dialog.open) dialog.showModal();
      dialog.scrollTop = 0;
      render();
    },
  };
}

export function showCampusPreview(reports, catalog) {
  preview ??= buildPreview();
  preview.open(reports, catalog);
}
