// Figure of the topics of each class (index.qmd): for twenty topics, the share of the French
// theses (blue dot) and of the American theses (orange dot) in the topic. A first row of buttons
// chooses the class (mostly French, shared, mostly American), a second the order: the largest
// topics, or the most typical of the class (highest ratio for the French class, lowest for the
// American class, closest to 1 for the shared class). Rows are keyed by topic: when the order
// changes, a topic slides to its new row; when the class changes, the rows fade into the new ones.
// rows: {class, label, France, us, n_fr, n_us, ratio, low, high, size_rank, typical_rank}
// (shares between 0 and 1; ratio of the two shares and its 95% interval; ranks from 0)

const COLOURS = { France: "#0072B2", us: "#D55E00" };
const CLASSES = [["Mostly French", "Mostly French topics"], ["Shared", "Shared topics"], ["Mostly American", "Mostly American topics"]];
const ORDERS = [["size_rank", "Largest"]]; // with several orders, buttons choose the order

export function topicsChart(d3, rows, { width = 900, n = 20, alt } = {}) {
  const labelWidth = Math.min(280, width * 0.4), rowHeight = 22, top = 8;
  const height = top + n * rowHeight + 44;
  const state = { cls: "Shared", order: "size_rank" };
  const fmt = d3.format(".1%"), num = d3.format(","), r2 = d3.format(".2f");

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const makeButtons = (data, key) => root.append("div").style("margin", "4px 0 6px").selectAll("button").data(data.length > 1 ? data : []).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px")
    .on("click", (event, d) => { if (state[key] !== d[0]) { state[key] = d[0]; tip.style("opacity", 0); draw(true); } });
  const classButtons = makeButtons(CLASSES, "cls");
  const orderButtons = makeButtons(ORDERS, "order");
  root.append("div").style("color", "#444").style("margin-bottom", "4px")
    .html(`<span style="color:${COLOURS.France}">●</span> share of the French theses &nbsp; <span style="color:${COLOURS.us}">●</span> share of the American theses. Hover a row to read the numbers.`);
  const svg = root.append("svg").attr("width", width).attr("height", height).attr("role", "img")
    .attr("aria-label", alt ?? "Dot plot of twenty topics of a class, with their share among French and American theses");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  // the same scale for the three classes and the two orders
  const x = d3.scaleLinear().domain([0, d3.max(rows, (d) => Math.max(d.France, d.us))]).nice().range([labelWidth + 10, width - 16]);
  const y = (k) => top + k * rowHeight + rowHeight / 2;
  svg.append("g").selectAll("line").data(x.ticks(6)).join("line").attr("x1", x).attr("x2", x)
    .attr("y1", top).attr("y2", top + n * rowHeight).attr("stroke", "#eee");
  svg.append("g").attr("transform", `translate(0,${top + n * rowHeight + 4})`).attr("color", "#666")
    .call(d3.axisBottom(x).ticks(6).tickFormat(d3.format(".0%")).tickSizeOuter(0));
  svg.append("text").attr("x", (labelWidth + width) / 2).attr("y", height - 6).attr("text-anchor", "middle").attr("fill", "#333")
    .text("Share of the theses of the country");
  const layer = svg.append("g");

  function draw(animate) {
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const shown = rows.filter((d) => d.class === state.cls && d[state.order] < n);
    const g = layer.selectAll("g.row").data(shown, (d) => d.class + "|" + d.label).join(
      (enter) => {
        const r = enter.append("g").attr("class", "row").attr("opacity", 0)
          .attr("transform", (d) => `translate(0,${y(d[state.order])})`);
        r.append("rect").attr("x", 0).attr("width", width).attr("y", -rowHeight / 2).attr("height", rowHeight).attr("fill", "transparent");
        r.append("text").attr("x", labelWidth).attr("y", 4).attr("text-anchor", "end").text((d) => d.label);
        r.append("line").attr("stroke", "#bbb").attr("stroke-width", 2).attr("x1", (d) => x(d.France)).attr("x2", (d) => x(d.us));
        r.append("circle").attr("r", 5.5).attr("fill", COLOURS.France).attr("cx", (d) => x(d.France));
        r.append("circle").attr("r", 5.5).attr("fill", COLOURS.us).attr("cx", (d) => x(d.us));
        r.on("mousemove", (event, d) => {
          const [mx, my] = d3.pointer(event, root.node());
          tip.html(`<strong>${d.label}</strong><br>${fmt(d.France)} of the French theses (${num(d.n_fr)}), ` +
            `${fmt(d.us)} of the American theses (${num(d.n_us)})<br>Ratio of the shares ${r2(d.ratio)} ` +
            `(95% interval ${r2(d.low)}-${r2(d.high)})`)
            .style("left", `${Math.min(mx + 12, width - 300)}px`).style("top", `${my + 12}px`).style("opacity", 1);
        }).on("mouseleave", () => tip.style("opacity", 0));
        return r;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove());
    g.transition(t).attr("opacity", 1).attr("transform", (d) => `translate(0,${y(d[state.order])})`);
    classButtons.style("background", (d) => (d[0] === state.cls ? "#333" : "#fff")).style("color", (d) => (d[0] === state.cls ? "#fff" : "#000"));
    orderButtons.style("background", (d) => (d[0] === state.order ? "#555" : "#fff")).style("color", (d) => (d[0] === state.order ? "#fff" : "#000"));
  }
  draw(false);
  return root.node();
}
