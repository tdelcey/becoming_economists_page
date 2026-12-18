// Interactive map of the theses (data: scripts/11_map_data.R), in the spirit of the map
// of EE_project: one point per thesis, drawn on a canvas; hover a point to read its
// topic, click it (or choose it in the list) to highlight the topic; scroll to zoom,
// drag to move. Used in index.qmd through Observable JS, which passes d3.

const COLOURS = { us: "#D55E00", mid: "#8E5BA8", fr: "#0072B2" };

const CSS = `
.bm-root { position: relative; font-size: 13px; line-height: 1.35; }
.bm-controls { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 12px; margin: 4px 0 8px; }
.bm-btn { border: 1px solid #bbb; background: #fff; border-radius: 4px; padding: 3px 10px; cursor: pointer; font-size: 13px; }
.bm-btn:hover { border-color: #555; }
.bm-btn.active { background: #333; color: #fff; border-color: #333; }
.bm-select { font-size: 13px; padding: 3px; max-width: 280px; }
.bm-stage { position: relative; border: 1px solid #e5e5e5; border-radius: 4px; overflow: hidden; cursor: grab; }
.bm-stage:active { cursor: grabbing; }
.bm-stage canvas, .bm-stage svg { position: absolute; left: 0; top: 0; }
.bm-stage svg { pointer-events: none; }
.bm-stage svg text { paint-order: stroke; stroke: #fff; stroke-width: 3.5px; stroke-linejoin: round;
                     font-size: 11.5px; font-weight: bold; fill: #222; }
.bm-tip { position: absolute; pointer-events: none; background: #fff; border: 1px solid #ccc; border-radius: 4px;
          padding: 8px 10px; width: 320px; box-shadow: 0 2px 8px rgba(0,0,0,.15); font-size: 12px; z-index: 10; }
.bm-words { color: #555; font-style: italic; }
.bm-card { margin-top: 10px; padding: 10px 12px; border-left: 4px solid #888; background: #fafafa; font-size: 13px; }
.bm-card ul { margin: 4px 0 6px; padding-left: 18px; }
.bm-legend { display: flex; align-items: center; gap: 6px; font-size: 12px; color: #444; }
.bm-hint { color: #666; font-size: 12px; }
`;

const pct = (x) => (x >= 0.1 ? (100 * x).toFixed(0) : x >= 0.01 ? (100 * x).toFixed(1) : (100 * x).toFixed(2)) + "%";

export function mapExplorer(d3, data, { width = 900, labels = 16 } = {}) {
  const { points, topics, n_france, n_us } = data;
  const N = points.x.length;
  const gradient = d3.scaleLinear().domain([0, 0.5, 1]).range([COLOURS.us, COLOURS.mid, COLOURS.fr])
    .interpolate(d3.interpolateLab).clamp(true);
  topics.forEach((t, k) => {
    t.index = k;
    t.n = t.n_fr + t.n_us;
    t.colour = gradient(t.frenchness);
    t.raw_colour = gradient(t.raw_frenchness);
  });
  const state = { mode: "topic", hover: null, selected: null, transform: d3.zoomIdentity };

  const root = d3.create("div").attr("class", "bm-root");
  root.append("style").text(CSS);

  // ---------------- controls ----------------
  const controls = root.append("div").attr("class", "bm-controls");
  const modeButtons = controls.append("span").selectAll("button")
    .data([["topic", "French share, weighted"], ["raw", "French share, unweighted"], ["country", "Country of the thesis"]])
    .join("button").attr("class", "bm-btn").style("margin-right", "4px").text((d) => d[1]);
  const select = controls.append("select").attr("class", "bm-select").attr("aria-label", "Highlight a topic");
  select.append("option").attr("value", "").text("Highlight a topic…");
  select.selectAll("option.topic").data([...topics].sort((a, b) => a.label.localeCompare(b.label)))
    .join("option").attr("class", "topic").attr("value", (t) => t.index).text((t) => t.label);
  const resetButton = controls.append("button").attr("class", "bm-btn").text("Reset view");
  const legend = controls.append("span").attr("class", "bm-legend");

  // ---------------- the stage: canvas for the points, svg for the labels ----------------
  const H = Math.round(Math.min(680, Math.max(420, width * 0.72)));
  const stage = root.append("div").attr("class", "bm-stage").style("width", `${width}px`).style("height", `${H}px`);
  const dpr = window.devicePixelRatio || 1;
  const canvas = stage.append("canvas").attr("width", width * dpr).attr("height", H * dpr)
    .style("width", `${width}px`).style("height", `${H}px`)
    .attr("role", "img").attr("aria-label", "Map of the theses: each point is a thesis, coloured by its topic or its country");
  const context = canvas.node().getContext("2d");
  context.scale(dpr, dpr);
  const overlay = stage.append("svg").attr("width", width).attr("height", H);
  const tip = root.append("div").attr("class", "bm-tip").style("opacity", 0);
  const card = root.append("div");
  root.append("p").attr("class", "bm-hint")
    .text("Hover a point to read its topic; click it, or choose a topic in the list, to highlight it. Scroll to zoom, drag to move.");

  // base scales: the whole map in the stage, proportions kept
  const PAD = 14;
  const [xa, xb] = d3.extent(points.x), [ya, yb] = d3.extent(points.y);
  const k0 = Math.min((width - 2 * PAD) / (xb - xa), (H - 2 * PAD) / (yb - ya));
  const ox = (width - k0 * (xb - xa)) / 2, oy = (H - k0 * (yb - ya)) / 2;
  const px = new Float32Array(N), py = new Float32Array(N);
  for (let j = 0; j < N; j++) {
    px[j] = ox + k0 * (points.x[j] - xa);
    py[j] = oy + k0 * (yb - points.y[j]);
  }
  const quadtree = d3.quadtree().x((j) => px[j]).y((j) => py[j]).addAll(d3.range(N));
  const largest = [...topics].sort((a, b) => b.n - a.n).slice(0, labels);

  // ---------------- drawing ----------------
  function colourOf(j) {
    if (state.mode === "topic") return topics[points.topic[j]].colour;
    if (state.mode === "raw") return topics[points.topic[j]].raw_colour;
    return points.country[j] ? COLOURS.us : COLOURS.fr;
  }
  function draw() {
    const t = state.transform;
    const focus = state.hover ?? state.selected;
    context.clearRect(0, 0, width, H);
    const size = Math.max(1.6, Math.min(4, 1.6 * Math.sqrt(t.k)));
    // first the points of the other topics (in grey if a topic is highlighted), then the topic
    context.globalAlpha = focus === null ? 0.55 : 0.35;
    for (let j = 0; j < N; j++) {
      if (focus !== null && points.topic[j] === focus) continue;
      context.fillStyle = focus === null ? colourOf(j) : "#d4d4d4";
      context.fillRect(t.applyX(px[j]) - size / 2, t.applyY(py[j]) - size / 2, size, size);
    }
    if (focus !== null) {
      context.globalAlpha = 0.85;
      const big = size * 1.3;
      for (let j = 0; j < N; j++) {
        if (points.topic[j] !== focus) continue;
        context.fillStyle = colourOf(j);
        context.fillRect(t.applyX(px[j]) - big / 2, t.applyY(py[j]) - big / 2, big, big);
      }
    }
    context.globalAlpha = 1;

    const shown = focus === null ? largest : [topics[focus]];
    overlay.selectAll("text").data(shown, (d) => d.index).join("text")
      .attr("text-anchor", "middle")
      .attr("x", (d) => t.applyX(ox + k0 * (d.label_x - xa)))
      .attr("y", (d) => t.applyY(oy + k0 * (yb - d.label_y)) - 6)
      .text((d) => d.label);

    modeButtons.classed("active", (d) => d[0] === state.mode);
    drawLegend();
  }
  let pending = false;
  const redraw = () => {
    if (pending) return;
    pending = true;
    requestAnimationFrame(() => { pending = false; draw(); });
  };

  function drawLegend() {
    legend.selectAll("*").remove();
    if (state.mode !== "country") {
      const raw = state.mode === "raw";
      legend.append("span").style("color", COLOURS.us).text("0% French");
      const id = "bm-grad";
      const svg = legend.append("svg").attr("width", 120).attr("height", 10);
      const g = svg.append("defs").append("linearGradient").attr("id", id);
      [0, 0.5, 1].forEach((o) => g.append("stop").attr("offset", o).attr("stop-color", gradient(o)));
      svg.append("rect").attr("width", 120).attr("height", 10).attr("fill", `url(#${id})`);
      legend.append("span").style("color", COLOURS.fr).text("100% French");
    } else {
      legend.append("span").style("color", COLOURS.fr).style("font-weight", "bold").text("● French thesis");
      legend.append("span").style("color", COLOURS.us).style("font-weight", "bold").text("● American thesis");
    }
  }

  // ---------------- what the tooltip and the card say about a topic ----------------
  const facts = (t) => `${t.n_fr.toLocaleString("en")} French theses (${pct(t.share_fr)} of the French theses),
    ${t.n_us.toLocaleString("en")} American theses (${pct(t.share_us)} of the American theses).
    French share, weighted: <strong>${pct(t.frenchness)}</strong>; unweighted: <strong>${pct(t.raw_frenchness)}</strong>.`;
  const tooltipHtml = (t) => `<strong>${t.label}</strong><br><span class="bm-words">${t.words}</span><br>${facts(t)}`;

  function showCard() {
    card.selectAll("*").remove();
    if (state.selected === null) return;
    const t = topics[state.selected];
    const c = card.append("div").attr("class", "bm-card").style("border-left-color", t.colour);
    c.append("div").html(`<strong style="font-size:15px">${t.label}</strong> &nbsp;<span class="bm-words">${t.words}</span>`);
    c.append("div").style("margin-top", "4px").html(facts(t));
    const list = (title, titles, colour) => {
      if (!titles || titles.length === 0) return;
      c.append("div").style("margin-top", "6px").style("color", colour).style("font-weight", "bold").text(title);
      c.append("ul").selectAll("li").data(titles).join("li").text((d) => d);
    };
    list("A few French theses", t.titles_fr, COLOURS.fr);
    list("A few American theses", t.titles_us, COLOURS.us);
  }

  // ---------------- interactions ----------------
  const zoom = d3.zoom().scaleExtent([1, 30])
    .on("zoom", (event) => { state.transform = event.transform; tip.style("opacity", 0); redraw(); });
  canvas.call(zoom);

  function pointAt(event) {
    const [mx, my] = d3.pointer(event, canvas.node());
    const [x, y] = state.transform.invert([mx, my]);
    return quadtree.find(x, y, 8 / state.transform.k);
  }
  canvas.on("mousemove", (event) => {
    const j = pointAt(event);
    const topic = j === undefined ? null : points.topic[j];
    if (topic !== state.hover) { state.hover = topic; redraw(); }
    if (topic === null) return tip.style("opacity", 0);
    const [mx, my] = d3.pointer(event, root.node());
    tip.html(tooltipHtml(topics[topic]))
      .style("left", `${mx + 340 > width ? mx - 334 : mx + 14}px`)
      .style("top", `${my + 14}px`)
      .style("opacity", 1);
  });
  canvas.on("mouseleave", () => { state.hover = null; tip.style("opacity", 0); redraw(); });
  canvas.on("click", (event) => {
    if (event.defaultPrevented) return; // end of a drag
    const j = pointAt(event);
    const topic = j === undefined ? null : points.topic[j];
    state.selected = topic === state.selected ? null : topic;
    select.property("value", state.selected ?? "");
    showCard();
    redraw();
  });
  select.on("change", function () {
    state.selected = this.value === "" ? null : +this.value;
    showCard();
    redraw();
  });
  modeButtons.on("click", (event, d) => { state.mode = d[0]; redraw(); });
  resetButton.on("click", () => {
    state.selected = null;
    select.property("value", "");
    showCard();
    canvas.transition().duration(500).call(zoom.transform, d3.zoomIdentity);
  });

  draw();
  return root.node();
}
