const SELECTED = "#ff9a86";
const ALTERNATE = "#9d8ecc";
const REPORT = "#ffd091";
const MAP_WIDTH = 1000;
const MAP_HEIGHT = 720;

const ROADS = [
  [[-50, 630], [1060, 630]],
  [[805, -60], [805, 780]],
  [[-40, 195], [1060, 195]],
  [[245, 195], [245, 780]],
  [[75, -50], [75, 780]],
  [[75, 390], [255, 390]],
  [[805, 390], [1060, 390]],
  [[954, -60], [954, 780]],
  [[-50, 75], [1060, 75]],
  [[455, -60], [455, 195]],
  [[610, -60], [610, 195]],
  [[-60, 542], [245, 542]],
  [[-60, 285], [245, 285]],
  [[390, 630], [390, 780]],
  [[592, 630], [592, 780]],
  [[805, 518], [1060, 518]],
];

const CAMPUS_BLOCKS = [
  [271, 226, 92, 65], [279, 312, 111, 63], [302, 398, 67, 41],
  [389, 227, 99, 108], [510, 221, 81, 43],
  [510, 366, 104, 83], [636, 312, 129, 83], [690, 235, 75, 55],
  [278, 550, 94, 53], [394, 521, 99, 49], [514, 517, 98, 72],
  [641, 520, 119, 64], [649, 415, 78, 29], [400, 448, 64, 24],
  [283, 463, 39, 24], [620, 283, 46, 20],
];

const STREETS = [
  ["N CAMPUS DRIVE", 405, 190, 0],
  ["UNIVERSITY AVENUE", 454, 605, 0],
  ["CANYON CREST DRIVE", 817, 482, Math.PI / 2],
  ["WEST CAMPUS DRIVE", 234, 380, -Math.PI / 2],
];

function path(ctx, points, width, color, dash = []) {
  ctx.beginPath();
  ctx.lineWidth = width;
  ctx.strokeStyle = color;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.setLineDash(dash);
  points.forEach(([x, y], i) => i ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
  ctx.stroke();
  ctx.setLineDash([]);
}

function circle(ctx, x, y, radius, color) {
  ctx.beginPath();
  ctx.arc(x, y, radius, 0, Math.PI * 2);
  ctx.fillStyle = color;
  ctx.fill();
}

function roundedRect(ctx, x, y, width, height, radius, color) {
  ctx.beginPath();
  ctx.roundRect(x, y, width, height, radius);
  ctx.fillStyle = color;
  ctx.fill();
}

function building(ctx, x, y, w, h, alternative = false) {
  roundedRect(ctx, x + 2, y + 5, w, h, 4, "#1a1326");
  roundedRect(ctx, x, y, w, h, 4, alternative ? "#312740" : "#30263c");
  roundedRect(ctx, x + 3, y + 3, w - 6, h - 6, 2, alternative ? "#342a45" : "#342840");
}

function label(ctx, text, x, y, size, color, weight = 550) {
  ctx.font = weight + " " + size + "px system-ui, sans-serif";
  ctx.textBaseline = "middle";
  ctx.fillStyle = color;
  ctx.fillText(text, x, y);
}

function baseMap(ctx, catalog) {
  ctx.fillStyle = "#231a32";
  ctx.fillRect(-600, -600, 2200, 1920);

  roundedRect(ctx, 264, 209, 524, 405, 24, "#211d33");
  roundedRect(ctx, 371, 345, 126, 95, 20, "#26363a");
  roundedRect(ctx, 521, 271, 95, 72, 17, "#26333a");
  roundedRect(ctx, 266, 252, 94, 106, 19, "#272a3a");
  roundedRect(ctx, 264, 13, 169, 45, 13, "#263239");
  roundedRect(ctx, 86, 403, 143, 119, 12, "#26343a");
  const trees = [[389, 365], [415, 380], [394, 416], [438, 435], [463, 396], [475, 385], [115, 428], [142, 442], [199, 455], [178, 490], [217, 499], [554, 291], [578, 319], [530, 325], [335, 45], [364, 34]];
  trees.forEach(([x, y], i) => {
    circle(ctx, x + 2, y + 2, 7 + i % 5, "#1d292f");
    circle(ctx, x, y, 7 + i % 5, "#304147");
  });

  const rows = [[101, 59], [303, 69], [555, 54], [658, 49]];
  const columns = [[-24, 80], [92, 136], [832, 105], [973, 95]];
  for (const [rowIndex, [y, h]] of rows.entries()) {
    for (const [colIndex, [x, w]] of columns.entries()) {
      const gaps = 8 + (rowIndex + colIndex) % 3 * 3;
      building(ctx, x, y, w * .54 - gaps, h, rowIndex % 2 === 0);
      building(ctx, x + w * .54, y + 7, w * .46, h - 7);
    }
  }
  [[269, 99, 86, 65], [367, 104, 70, 57], [478, 100, 108, 63], [635, 96, 150, 64],
    [416, 655, 151, 51], [608, 657, 154, 55], [853, 224, 68, 148], [852, 415, 64, 77],
    [851, 547, 74, 61], [101, 212, 121, 56], [104, 390 - 25, 115, 11]]
    .forEach(([x, y, w, h]) => building(ctx, x, y, w, h, true));
  CAMPUS_BLOCKS.forEach(([x, y, w, h], i) => building(ctx, x, y, w, h, i % 3 === 0));

  ROADS.forEach((road, i) => path(ctx, road, i < 2 ? 25 : 17, "#1b142a"));
  ROADS.forEach((road, i) => path(ctx, road, i < 2 ? 19 : 12, i < 2 ? "#3d314e" : "#342841"));
  ROADS.slice(0, 3).forEach(road => path(ctx, road, 1, "#52435f", [5, 9]));

  if (catalog) {
    for (const segment of Object.values(catalog.segments)) {
      const start = catalog.nodes[segment.start];
      const end = catalog.nodes[segment.end];
      if (!((start.y === end.y && start.y === 630) || (start.x === end.x && start.x === 805))) {
        path(ctx, [[start.x, start.y], [end.x, end.y]], 9, "#2f2941");
        path(ctx, [[start.x, start.y], [end.x, end.y]], 1.2, "#54445f", [3, 5]);
      }
    }
  }
  for (const [name, x, y, rotation] of STREETS) {
    ctx.save();
    ctx.translate(x, y);
    ctx.rotate(rotation);
    label(ctx, name, 0, 0, 11, "#a595b8", 680);
    ctx.restore();
  }
  label(ctx, "UC RIVERSIDE", 514, 342, 17, "#9989a9", 680);
  label(ctx, "BOTANIC GARDENS", 386, 372, 9, "#a0aaac", 600);
}

function placeTag(ctx, name, point, dot, scale) {
  const [x, y] = point;
  const anchorLeft = x > 720;
  const fontSize = Math.max(14, 9 / scale);
  ctx.font = "680 " + fontSize + "px system-ui, sans-serif";
  const boxWidth = ctx.measureText(name).width + 20;
  const boxX = anchorLeft ? x - boxWidth - 17 : x - 10;
  const boxHeight = fontSize + 13;
  const boxY = anchorLeft ? y - boxHeight - 9 : y + 14;
  roundedRect(ctx, boxX, boxY + 2, boxWidth, boxHeight, 6, "#130d20a0");
  roundedRect(ctx, boxX, boxY, boxWidth, boxHeight, 6, "#322341");
  label(ctx, name, boxX + 10, boxY + boxHeight / 2, fontSize, "#fff3ef", 680);
  circle(ctx, x, y, 14, "#1d142c");
  circle(ctx, x, y, 10, dot);
  circle(ctx, x, y, 4, "#262035");
}

export class CampusMap {
  constructor(canvas, onReport) {
    this.canvas = canvas;
    this.ctx = canvas.getContext("2d");
    this.onReport = onReport;
    this.zoom = 1;
    this.hits = [];
    this.model = {};
    new ResizeObserver(() => this.draw()).observe(canvas);

    canvas.addEventListener("pointermove", event => {
      canvas.classList.toggle("selectable", Boolean(this.hitReport(event)));
    });
    canvas.addEventListener("click", event => {
      const match = this.hitReport(event);
      if (match) this.onReport(match.id);
    });
  }

  hitReport(event) {
    const bounds = this.canvas.getBoundingClientRect();
    const x = (event.clientX - bounds.left - this.offsetX) / this.scale;
    const y = (event.clientY - bounds.top - this.offsetY) / this.scale;
    return this.hits.find(hit => Math.hypot(hit.x - x, hit.y - y) < 17);
  }

  setZoom(factor) {
    this.zoom = factor ? Math.max(1, Math.min(1.95, this.zoom * factor)) : 1;
    this.draw();
    return this.zoom;
  }

  update(model) {
    this.model = model;
    this.draw();
  }

  draw() {
    const { canvas, ctx, model } = this;
    const w = canvas.clientWidth;
    const h = canvas.clientHeight;
    if (!w || !h) return;

    const dpr = Math.min(devicePixelRatio || 1, 2);
    const pixelWidth = Math.round(w * dpr);
    const pixelHeight = Math.round(h * dpr);
    if (canvas.width !== pixelWidth || canvas.height !== pixelHeight) {
      canvas.width = pixelWidth;
      canvas.height = pixelHeight;
    }
    const fitWidth = w < 550 ? 890 : MAP_WIDTH;
    this.scale = Math.min(w / fitWidth, h / MAP_HEIGHT) * this.zoom;
    this.offsetX = (w - MAP_WIDTH * this.scale) / 2;
    this.offsetY = (h - MAP_HEIGHT * this.scale) / 2;
    ctx.setTransform(dpr * this.scale, 0, 0, dpr * this.scale, dpr * this.offsetX, dpr * this.offsetY);

    baseMap(ctx, model.catalog);
    if (model.catalog) {
      const endpoints = [model.origin, model.destination];
      for (const id of model.catalog.places) {
        if (endpoints.includes(id)) continue;
        const node = model.catalog.nodes[id];
        if (node.y === 630) {
          circle(ctx, node.x, node.y, 4, "#b09ac5");
          label(ctx, node.name, node.x - 42, node.y + 24, 12, "#bbabc7");
        } else {
          label(ctx, node.name, node.x - 37, node.y + 17, 13, "#bbabc7");
        }
      }
    }

    for (const route of model.routes || []) {
      if (route.id === model.route?.id) continue;
      path(ctx, route.path, 10, "#191226");
      path(ctx, route.path, 4, ALTERNATE, [8, 6]);
    }
    if (model.route) {
      path(ctx, model.route.path, 18, "#251728");
      path(ctx, model.route.path, 12, "#ff9a8640");
      path(ctx, model.route.path, 6, SELECTED);
      model.route.segments.forEach((segment, i) => {
        if (model.route.flags.includes(segment)) {
          path(ctx, model.route.path.slice(i, i + 2), 3, "#813e51", [3, 7]);
        }
      });
    }

    this.hits = [];
    const groups = new Map();
    for (const report of model.reports || []) {
      const offset = groups.get(report.segment_id) || 0;
      groups.set(report.segment_id, offset + 1);
      const x = report.point[0] + offset * 18;
      const y = report.point[1] - offset * 15;
      this.hits.push({ x, y, id: report.id });
      if (report.id === model.reportId) circle(ctx, x, y, 22, "#ffd09144");
      circle(ctx, x, y, 13, "#24172c");
      circle(ctx, x, y, 10, report.verified ? REPORT : "#756079");
      label(ctx, "!", x - 2.35, y, 13, report.verified ? "#302035" : "#fff3ef", 800);
    }

    if (model.catalog && model.origin && model.destination) {
      const origin = model.catalog.nodes[model.origin];
      const destination = model.catalog.nodes[model.destination];
      placeTag(ctx, origin.name, [origin.x, origin.y], "#93e6cd", this.scale);
      placeTag(ctx, destination.name, [destination.x, destination.y], SELECTED, this.scale);
    }
    const alert = model.walk?.alerts.at(-1);
    if (alert?.kind === "contact" && alert.point) {
      const [x, y] = alert.point;
      path(ctx, [[x, y], [x + 14, y - 14]], 2, "#ffd091");
      circle(ctx, x + 14, y - 14, 12, "#ffd091");
      label(ctx, "!", x + 11.7, y - 14, 14, "#302035", 800);
    }
    if (model.walk && model.walk.status !== "ended") {
      const [x, y] = model.walk.point;
      circle(ctx, x, y, 19, "#c49aff50");
      circle(ctx, x, y, 11, "#fff0ff");
      circle(ctx, x, y, 7, "#9f61ea");
    }
  }
}
