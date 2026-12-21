// Figure of the largest topics of each class (index.qmd): for ten topics, the share of the
// French theses (blue dot) and of the American theses (orange dot) in the topic. Buttons choose
// the class (mostly French, shared, mostly American); when it changes, the dots slide to their
// new values and the names of the topics fade into the new ones.
// rows: {class, label, rank (0 = largest), France, us} (shares between 0 and 1)

const COLOURS = { France: "#0072B2", us: "#D55E00" };
const CLASSES = [["Mostly French", "Mostly French topics"], ["Shared", "Shared topics"], ["Mostly American", "Mostly American topics"]];

export function topicsChart(d3, rows, { width = 900, alt } = {}) {
  const n = d3.max(rows, (d) => d.rank) + 1;
  const labelWidth = Math.min(300, width * 0.42), rowHeight = 30, top = 10;
  const height = top + n * rowHeight + 44;
  const state = { cls: "Shared" };

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 8px").selectAll("button").data(CLASSES).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  root.append("div").style("color", "#444").style("margin-bottom", "4px")
    .html(`<span style="color:${COLOURS.France}">●</span> share of the French theses &nbsp; <span style="color:${COLOURS.us}">●</span> share of the American theses. Hover a row to read the values.`);
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Dot plot of the ten largest topics of a class, with their share among French and American theses");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  // the same scale for the three classes: the shares can be compared from one class to the next
  const x = d3.scaleLinear().domain([0, d3.max(rows, (d) => Math.max(d.France, d.us))]).nice()
    .range([labelWidth + 10, width - 16]);
  const y = (k) => top + k * rowHeight + rowHeight / 2;
  svg.append("g").attr("transform", `translate(0,${top + n * rowHeight + 4})`).attr("color", "#666")
    .call(d3.axisBottom(x).ticks(6).tickFormat(d3.format(".0%")).tickSizeOuter(0));
  svg.append("text").attr("x", (labelWidth + width) / 2).attr("y", height - 6).attr("text-anchor", "middle").attr("fill", "#333")
    .text("Share of the theses of the country");
  svg.append("g").selectAll("line").data(x.ticks(6)).join("line").attr("x1", x).attr("x2", x)
    .attr("y1", top).attr("y2", top + n * rowHeight).attr("stroke", "#eee");

  const ranks = d3.range(n);
  const line = svg.append("g").selectAll("line").data(ranks).join("line").attr("y1", y).attr("y2", y)
    .attr("stroke", "#bbb").attr("stroke-width", 2);
  const dotFr = svg.append("g").selectAll("circle").data(ranks).join("circle").attr("cy", y).attr("r", 6).attr("fill", COLOURS.France);
  const dotUs = svg.append("g").selectAll("circle").data(ranks).join("circle").attr("cy", y).attr("r", 6).attr("fill", COLOURS.us);
  const names = svg.append("g").selectAll("text").data(ranks).join("text").attr("x", labelWidth).attr("y", (k) => y(k) + 4)
    .attr("text-anchor", "end");
  const fmt = d3.format(".1%");
  svg.append("g").selectAll("rect").data(ranks).join("rect").attr("x", 0).attr("width", width)
    .attr("y", (k) => top + k * rowHeight).attr("height", rowHeight).attr("fill", "transparent")
    .on("mousemove", (event, k) => {
      const d = shown()[k];
      if (!d) return;
      const [mx, my] = d3.pointer(event, root.node());
      tip.html(`<strong>${d.label}</strong><br>${fmt(d.France)} of the French theses, ${fmt(d.us)} of the American theses`)
        .style("left", `${Math.min(mx + 12, width - 260)}px`).style("top", `${my + 12}px`).style("opacity", 1);
    })
    .on("mouseleave", () => tip.style("opacity", 0));

  const shown = () => {
    const out = [];
    rows.filter((d) => d.class === state.cls).forEach((d) => (out[d.rank] = d));
    return out;
  };

  function draw(animate) {
    const data = shown();
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const xs = (k, key) => (data[k] ? x(data[k][key]) : x(0));
    line.transition(t).attr("x1", (k) => xs(k, "France")).attr("x2", (k) => xs(k, "us")).attr("opacity", (k) => (data[k] ? 1 : 0));
    dotFr.transition(t).attr("cx", (k) => xs(k, "France")).attr("opacity", (k) => (data[k] ? 1 : 0));
    dotUs.transition(t).attr("cx", (k) => xs(k, "us")).attr("opacity", (k) => (data[k] ? 1 : 0));
    // the names fade out, change, and fade in
    names.transition(t).duration(animate ? 300 : 0).attr("opacity", 0)
      .transition().duration(animate ? 500 : 0).attr("opacity", 1)
      .on("start", function (k) { d3.select(this).text(data[k]?.label ?? ""); });
    buttons.style("background", (d) => (d[0] === state.cls ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.cls ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.cls) { state.cls = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
