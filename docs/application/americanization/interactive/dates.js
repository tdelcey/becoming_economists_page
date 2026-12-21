// Mean date of each topic in the United States and in France, since 1950 (index.qmd). One node
// per topic, sized by its number of French theses. Buttons choose which topics are named:
// those with a clear difference, those later in France, earlier in France, or with no clear
// difference; the others fade to grey. The nodes are pushed slightly apart so that they do not
// overlap (hover gives the exact values), and the names are placed where they hit no other name.
// Scroll to zoom, drag to move: the nodes move apart, their size does not change.
// rows: {label, n_fr, n_us, date_fr, date_us, se_fr, se_us, delay, delay_se, order}

const COLOURS = { "Later in France": "#D55E00", "No clear difference": "#999999", "Earlier in France": "#0072B2" };
const VIEWS = [
  ["clear", "Clear differences", (d) => d.order !== "No clear difference"],
  ["later", "Later in France", (d) => d.order === "Later in France"],
  ["earlier", "Earlier in France", (d) => d.order === "Earlier in France"],
  ["none", "No clear difference", (d) => d.order === "No clear difference"],
];

export function datesChart(d3, rows, { width = 900, alt } = {}) {
  const margin = { top: 10, right: 16, bottom: 46, left: 60 };
  // a square plot: the same number of years on both axes
  const side = Math.min(width - margin.left - margin.right, 1000);
  const height = margin.top + side + margin.bottom;
  const all = rows.flatMap((d) => [d.date_fr, d.date_us]);
  const domain = [Math.floor(d3.min(all) / 5) * 5, Math.ceil(d3.max(all) / 5) * 5];
  const x = d3.scaleLinear().domain(domain).range([margin.left, margin.left + side]);
  const y = d3.scaleLinear().domain(domain).range([margin.top + side, margin.top]);
  const r = d3.scaleSqrt().domain([0, d3.max(rows, (d) => d.n_fr)]).range([0, Math.max(9, side / 60)]);
  const state = { view: "clear" };
  const year = d3.format(".1f");

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 6px").selectAll("button").data(VIEWS).join("button")
    .text((d) => d[1]).style("margin", "0 6px 4px 0").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  root.append("div").style("color", "#444").style("margin-bottom", "4px")
    .html(`<span style="color:${COLOURS["Later in France"]}">●</span> centred later in France &nbsp; ` +
      `<span style="color:${COLOURS["Earlier in France"]}">●</span> centred earlier in France &nbsp; ` +
      `<span style="color:${COLOURS["No clear difference"]}">●</span> no clear difference. Size: number of French theses. Hover a node to read its values; scroll to zoom, drag to move.`);
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Scatter plot of the mean date of each topic in American theses (horizontal) and in French theses (vertical)");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  const xAxis = svg.append("g").attr("transform", `translate(0,${margin.top + side})`).attr("color", "#555");
  const yAxis = svg.append("g").attr("transform", `translate(${margin.left},0)`).attr("color", "#555");
  const axes = (zx, zy) => {
    const ticks = (scale) => scale.ticks(8).filter(Number.isInteger);
    xAxis.call(d3.axisBottom(zx).tickValues(ticks(zx)).tickFormat(d3.format("d")).tickSize(-side))
      .call((g) => g.selectAll(".tick line").attr("stroke", "#eee")).call((g) => g.select(".domain").remove());
    yAxis.call(d3.axisLeft(zy).tickValues(ticks(zy)).tickFormat(d3.format("d")).tickSize(-side))
      .call((g) => g.selectAll(".tick line").attr("stroke", "#eee")).call((g) => g.select(".domain").remove());
  };
  axes(x, y);
  svg.append("text").attr("x", margin.left + side / 2).attr("y", height - 8).attr("text-anchor", "middle").attr("fill", "#333")
    .text("Mean date in American theses");
  svg.append("text").attr("transform", `translate(16,${margin.top + side / 2}) rotate(-90)`).attr("text-anchor", "middle")
    .attr("fill", "#333").text("Mean date in French theses");
  // everything inside the plot is clipped to it, so that it can be zoomed
  const clipId = `dates-clip-${Math.random().toString(36).slice(2)}`;
  svg.append("clipPath").attr("id", clipId).append("rect")
    .attr("x", margin.left).attr("y", margin.top).attr("width", side).attr("height", side);
  const plot = svg.append("g").attr("clip-path", `url(#${clipId})`);
  const diagonal = plot.append("line").attr("stroke", "#777").attr("stroke-dasharray", "5 4");
  svg.append("text").attr("x", x(domain[1]) - 4).attr("y", y(domain[1]) + 14).attr("text-anchor", "end").attr("fill", "#555")
    .text("Same date in both countries (dashed line)");

  // the nodes start at their exact place and are pushed apart until they no longer overlap
  const nodes = rows.map((d) => ({ ...d, x0: x(d.date_us), y0: y(d.date_fr), x: x(d.date_us), y: y(d.date_fr), r: r(d.n_fr) }));
  d3.forceSimulation(nodes).force("x", d3.forceX((d) => d.x0).strength(0.4)).force("y", d3.forceY((d) => d.y0).strength(0.4))
    .force("collide", d3.forceCollide((d) => d.r + 1)).stop().tick(200);

  const lines = plot.append("g"), dots = plot.append("g"), names = plot.append("g");
  const dot = dots.selectAll("circle").data(nodes, (d) => d.label).join("circle")
    .attr("r", (d) => d.r).attr("stroke", "#fff").attr("stroke-width", 0.8)
    .on("mousemove", (event, d) => {
      const [mx, my] = d3.pointer(event, root.node());
      tip.html(`<strong>${d.label}</strong><br>Mean date: ${year(d.date_us)} in the United States (± ${year(1.96 * d.se_us)}), ` +
        `${year(d.date_fr)} in France (± ${year(1.96 * d.se_fr)})<br>Gap, France − United States: ${d.delay >= 0 ? "+" : "−"}${year(Math.abs(d.delay))} years ` +
        `(standard error ${year(d.delay_se)}): ${{ "Later in France": "later in France", "Earlier in France": "earlier in France", "No clear difference": "no clear difference" }[d.order]}<br>${d3.format(",")(d.n_fr)} French and ${d3.format(",")(d.n_us)} American theses since 1950`)
        .style("left", `${Math.min(mx + 12, width - 330)}px`).style("top", `${my + 12}px`).style("opacity", 1);
      d3.select(event.currentTarget).attr("stroke", "#000");
    })
    .on("mouseleave", (event) => { tip.style("opacity", 0); d3.select(event.currentTarget).attr("stroke", "#fff"); });

  // names: for each view, the topics named are placed one after the other, largest first, at
  // the first place around their node that hits no node and no name already placed
  const textWidth = (s) => s.length * 6.1 + 4, textHeight = 13;
  const hits = (a, b) => a.x0 < b.x1 && b.x0 < a.x1 && a.y0 < b.y1 && b.y0 < a.y1;
  function place(named) {
    const boxes = [], out = new Map();
    const free = (box, self) => box.x0 > margin.left && box.x1 < width - 2 && box.y0 > margin.top && box.y1 < margin.top + side &&
      !boxes.some((b) => hits(box, b)) &&
      !nodes.some((n) => n !== self && hits(box, { x0: n.x - n.r, x1: n.x + n.r, y0: n.y - n.r, y1: n.y + n.r }));
    for (const d of [...named].sort((a, b) => b.n_fr - a.n_fr)) {
      const w = textWidth(d.label);
      let chosen = null;
      for (const gap of [3, 14, 28, 44, 62]) {
        const g = d.r + gap;
        for (const [dx, dy, anchor] of [[g, 0, "start"], [-g, 0, "end"], [0, -g, "middle"], [0, g, "middle"],
          [g * 0.7, -g * 0.7, "start"], [-g * 0.7, -g * 0.7, "end"], [g * 0.7, g * 0.7, "start"], [-g * 0.7, g * 0.7, "end"]]) {
          const tx = d.x + dx, ty = d.y + dy;
          const x0 = anchor === "start" ? tx : anchor === "end" ? tx - w : tx - w / 2;
          const box = { x0, x1: x0 + w, y0: ty - textHeight / 2, y1: ty + textHeight / 2 };
          if (free(box, d)) { chosen = { tx, ty, anchor, box, far: gap > 3 }; break; }
        }
        if (chosen) break;
      }
      if (!chosen) { // no free place: to the right of the node, even if it hits another name
        const x0 = d.x + d.r + 3;
        chosen = { tx: x0, ty: d.y, anchor: "start", box: { x0, x1: x0 + w, y0: d.y - 6, y1: d.y + 6 }, far: false };
      }
      boxes.push(chosen.box);
      out.set(d.label, chosen);
    }
    return out;
  }
  const placements = new Map(VIEWS.map(([key, , test]) => [key, place(nodes.filter(test))]));

  // zoom: the nodes move apart, their size does not change; the names follow their node
  let zoom = d3.zoomIdentity;
  const px = (d) => zoom.applyX(d.x), py = (d) => zoom.applyY(d.y);
  const nameX = (d, where) => px(d) + where.get(d.label).tx - d.x, nameY = (d, where) => py(d) + where.get(d.label).ty - d.y;
  function position() {
    const where = placements.get(state.view);
    dot.attr("cx", px).attr("cy", py);
    names.selectAll("text").attr("x", (d) => nameX(d, where)).attr("y", (d) => nameY(d, where) + 4);
    lines.selectAll("line").attr("x1", px).attr("y1", py).attr("x2", (d) => nameX(d, where)).attr("y2", (d) => nameY(d, where));
    diagonal.attr("x1", zoom.applyX(x(domain[0]))).attr("y1", zoom.applyY(y(domain[0])))
      .attr("x2", zoom.applyX(x(domain[1]))).attr("y2", zoom.applyY(y(domain[1])));
    axes(zoom.rescaleX(x), zoom.rescaleY(y));
  }
  const extent = [[margin.left, margin.top], [margin.left + side, margin.top + side]];
  svg.call(d3.zoom().scaleExtent([1, 8]).extent(extent).translateExtent(extent)
    .on("zoom", (event) => { zoom = event.transform; tip.style("opacity", 0); position(); }));

  function draw(animate) {
    const view = VIEWS.find((v) => v[0] === state.view);
    const where = placements.get(state.view);
    const named = nodes.filter((d) => where.has(d.label));
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    dot.transition(t).attr("fill", (d) => (view[2](d) ? COLOURS[d.order] : "#d9d9d9"))
      .attr("fill-opacity", (d) => (view[2](d) ? 0.85 : 0.6));
    // names and their leader lines: the old ones fade out, the new ones fade in
    names.selectAll("text").data(named, (d) => d.label).join(
      (enter) => enter.append("text").attr("opacity", 0).attr("font-size", 11).attr("fill", "#222")
        .attr("paint-order", "stroke").attr("stroke", "#fff").attr("stroke-width", 3).text((d) => d.label)
        .attr("x", (d) => nameX(d, where)).attr("y", (d) => nameY(d, where) + 4),
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .attr("text-anchor", (d) => where.get(d.label).anchor)
      .transition(t).attr("opacity", 1).attr("x", (d) => nameX(d, where)).attr("y", (d) => nameY(d, where) + 4);
    lines.selectAll("line").data(named.filter((d) => where.get(d.label).far), (d) => d.label).join(
      (enter) => enter.append("line").attr("opacity", 0).attr("stroke", "#999").attr("stroke-width", 0.8)
        .attr("x1", px).attr("y1", py).attr("x2", (d) => nameX(d, where)).attr("y2", (d) => nameY(d, where)),
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .transition(t).attr("opacity", 1).attr("x1", px).attr("y1", py).attr("x2", (d) => nameX(d, where)).attr("y2", (d) => nameY(d, where));
    buttons.style("background", (d) => (d[0] === state.view ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.view ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.view) { state.view = d[0]; tip.style("opacity", 0); draw(true); } });
  position();
  draw(false);
  return root.node();
}
