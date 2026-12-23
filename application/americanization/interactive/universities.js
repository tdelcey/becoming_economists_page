// Heatmap of the proximity of each university to the theses of the other country, by decade
// (index.qmd). Buttons switch between French universities, the same with only the theses written in French, and US universities; the cells and the
// names move, fade and grow into their new place.
// cells: {country, name, decade, proximity, n, rank} (rank: order of the rows, 0 at the top)

const BLUE = "#0072B2", PURPLE = "#8E5BA8", ORANGE = "#D55E00";
const VIEWS = [
  ["France", "French universities", "US titles among the closest", [BLUE, PURPLE, ORANGE]],
  ["France, in French", "French universities, theses in French only", "US titles among the closest", [BLUE, PURPLE, ORANGE]],
  ["United States", "US universities", "French titles among the closest", [ORANGE, PURPLE, BLUE]],
];

export function universitiesChart(d3, cells, { width = 900, alt } = {}) {
  const decades = [...new Set(cells.map((d) => d.decade))].sort((a, b) => a - b);
  const rows = Math.max(...VIEWS.map(([c]) => new Set(cells.filter((d) => d.country === c).map((d) => d.name)).size));
  const left = Math.min(170, width * 0.24), top = 56, rowHeight = 22;
  const height = top + rows * rowHeight + 30;
  const x = d3.scaleBand().domain(decades).range([left, width - 4]).padding(0.06);
  const state = { country: "France" };

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 6px").selectAll("button").data(VIEWS).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Heatmap of the proximity of each university to the theses of the other country, by decade");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  // legend: a gradient whose colours change with the view
  const legend = svg.append("g").attr("transform", `translate(${left},0)`);
  const legendTitle = legend.append("text").attr("y", 12).attr("font-weight", "bold");
  const gradient = svg.append("defs").append("linearGradient").attr("id", "university-gradient");
  const stops = gradient.selectAll("stop").data([0, 0.5, 1]).join("stop").attr("offset", (d) => d);
  legend.append("rect").attr("y", 20).attr("width", 180).attr("height", 9).attr("fill", "url(#university-gradient)");
  const legendScale = d3.scaleLinear().domain([0.15, 0.65]).range([0, 180]);
  legend.append("g").attr("transform", "translate(0,29)").attr("color", "#555")
    .call(d3.axisBottom(legendScale).tickValues([0.2, 0.3, 0.4, 0.5, 0.6]).tickFormat(d3.format(".0%")).tickSize(3));

  svg.append("g").attr("transform", `translate(0,${top + rows * rowHeight + 4})`).attr("color", "#555")
    .call(d3.axisBottom(x).tickSize(0).tickFormat((d) => `${d}s`)).call((g) => g.select(".domain").remove())
    .selectAll("text").attr("font-size", 10);
  const cellLayer = svg.append("g"), nameLayer = svg.append("g");

  function draw(animate) {
    const view = VIEWS.find((v) => v[0] === state.country);
    const colour = d3.scaleLinear().domain([0.15, 0.4, 0.65]).range(view[3]).interpolate(d3.interpolateLab).clamp(true);
    const shown = cells.filter((d) => d.country === state.country);
    const names = [...new Map(shown.map((d) => [d.name, d.rank])).entries()].sort((a, b) => a[1] - b[1]).map((d) => d[0]);
    const y = (name) => top + names.indexOf(name) * rowHeight;
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const key = (d) => d.country + "|" + d.name + "|" + d.decade;
    const centreX = (d) => x(d.decade) + x.bandwidth() / 2, centreY = (d) => y(d.name) + rowHeight / 2;

    const groups = cellLayer.selectAll("g.cell").data(shown, key).join(
      (enter) => {
        const g = enter.append("g").attr("class", "cell").attr("opacity", 0)
          .attr("transform", (d) => `translate(${centreX(d)},${centreY(d)}) scale(0.2)`);
        g.append("rect").attr("x", -x.bandwidth() / 2).attr("y", -(rowHeight - 2) / 2)
          .attr("width", x.bandwidth()).attr("height", rowHeight - 2).attr("rx", 2).attr("fill", (d) => colour(d.proximity));
        g.append("text").attr("text-anchor", "middle").attr("dy", "0.35em").attr("fill", "#fff").attr("font-size", 10.5)
          .text((d) => Math.round(100 * d.proximity));
        g.on("mousemove", (event, d) => {
          const [mx, my] = d3.pointer(event, root.node());
          tip.html(`<strong>${d.name}</strong>, ${d.decade}s: ${Math.round(100 * d.proximity)}% (${d.n} theses${d.country === "France, in French" ? " written in French" : ""})`)
            .style("left", `${Math.min(mx + 12, width - 240)}px`).style("top", `${my + 12}px`).style("opacity", 1);
        }).on("mouseleave", () => tip.style("opacity", 0));
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0)
        .attr("transform", (d) => `translate(${centreX(d)},${centreY(d)}) scale(0.2)`).remove());
    groups.transition(t).attr("opacity", 1).attr("transform", (d) => `translate(${centreX(d)},${centreY(d)}) scale(1)`);

    nameLayer.selectAll("text").data(names, (d) => state.country + "|" + d).join(
      (enter) => enter.append("text").attr("x", left - 6).attr("text-anchor", "end").attr("dy", "0.35em")
        .attr("y", (d) => y(d) + rowHeight / 2).attr("opacity", 0).text((d) => d),
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .transition(t).attr("opacity", 1).attr("y", (d) => y(d) + rowHeight / 2);

    legendTitle.text(`${view[2]} (%)`);
    stops.transition(t).attr("stop-color", (d) => colour(0.15 + d * 0.5));
    buttons.style("background", (d) => (d[0] === state.country ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.country ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.country) { state.country = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
