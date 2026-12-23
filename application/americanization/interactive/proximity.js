// Proximity of the titles to the other country, moving average over five years (index.qmd).
// Buttons switch between the two directions, France to the United States and the reverse.
// The main line (all the theses of the country) moves to its new values; the lines by
// language of the French theses fade in and out.
// rows: {direction, set, main (true for all the theses of the country), year, mean, se, n}
// (year: middle of the window; the dots are hidden and appear on hover)

const DIRECTIONS = [
  ["France", "From France to the United States", "US titles among the closest"],
  ["United States", "From the United States to France", "French titles among the closest"],
];
const COLOURS = { "All French theses": "#737373", "Written in French": "#0072B2", "Written in English": "#CC79A7",
                  "US theses": "#D55E00" };

export function proximityChart(d3, rows, { width = 900, alt } = {}) {
  const height = Math.min(440, Math.max(320, width * 0.5));
  const margin = { top: 36, right: 16, bottom: 30, left: 56 };
  const x = d3.scaleLinear().domain([1905, 2025]).range([margin.left, width - margin.right]);
  const y = d3.scaleLinear().domain([0.2, 0.6]).range([height - margin.bottom, margin.top]);
  const state = { direction: "France" };

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 6px").selectAll("button").data(DIRECTIONS).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Line chart of the share of titles of the other country among the closest titles, moving average over five years");

  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);
  const pct = d3.format(".0%");

  svg.append("g").attr("transform", `translate(0,${height - margin.bottom})`).attr("color", "#555")
    .call(d3.axisBottom(x).tickValues(d3.range(1920, 2030, 20)).tickFormat(d3.format("d")));
  svg.append("g").attr("transform", `translate(${margin.left},0)`).attr("color", "#555")
    .call(d3.axisLeft(y).ticks(4).tickFormat(d3.format(".0%")).tickSize(-(width - margin.left - margin.right)))
    .call((g) => g.selectAll(".tick line").attr("stroke", "#e6e6e6")).call((g) => g.select(".domain").remove());
  const yTitle = svg.append("text").attr("transform", `translate(14,${(height - margin.bottom + margin.top) / 2}) rotate(-90)`)
    .attr("text-anchor", "middle").attr("fill", "#333");
  svg.append("line").attr("x1", margin.left).attr("x2", width - margin.right).attr("y1", y(0.5)).attr("y2", y(0.5))
    .attr("stroke", "#666").attr("stroke-dasharray", "5 4");
  svg.append("text").attr("x", margin.left + 6).attr("y", y(0.5) - 6).attr("fill", "#444").text("Two countries completely mixed");
  const legend = svg.append("g").attr("transform", `translate(${margin.left},14)`);
  const layer = svg.append("g");

  const line = d3.line().x((d) => x(d.year)).y((d) => y(d.mean));
  const band = d3.area().x((d) => x(d.year)).y0((d) => y(d.mean - 1.96 * d.se)).y1((d) => y(d.mean + 1.96 * d.se));

  function draw(animate) {
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const shown = d3.groups(rows.filter((d) => d.direction === state.direction), (d) => d.set)
      .map(([set, points]) => ({ set, main: points[0].main, points: points.sort((a, b) => a.year - b.year) }));
    // the main line keeps its key: it moves instead of disappearing
    const key = (d) => (d.main ? "main" : d.set);

    const series = layer.selectAll("g.series").data(shown, key).join(
      (enter) => {
        const g = enter.append("g").attr("class", "series").attr("opacity", 0);
        g.append("path").attr("class", "band").attr("stroke", "none").attr("fill-opacity", 0.15);
        g.append("path").attr("class", "line").attr("fill", "none").attr("stroke-width", 2.2);
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove());
    series.transition(t).attr("opacity", 1);
    series.select("path.band").transition(t).attr("d", (d) => band(d.points)).attr("fill", (d) => COLOURS[d.set]);
    series.select("path.line").transition(t).attr("d", (d) => line(d.points)).attr("stroke", (d) => COLOURS[d.set]);
    series.selectAll("circle").data((d) => d.points.map((p) => ({ ...p, colour: COLOURS[d.set] })), (p) => p.year).join(
      (enter) => enter.append("circle").attr("r", 5).attr("opacity", 0).attr("cx", (p) => x(p.year)).attr("cy", (p) => y(p.mean))
        .on("mousemove", (event, p) => {
          const [mx, my] = d3.pointer(event, root.node());
          d3.select(event.currentTarget).attr("opacity", 1);
          tip.html(`<strong>${p.set}, ${p.year - 2}-${p.year + 2}</strong><br>${pct(p.mean)} ` +
            `(95% interval ${pct(p.mean - 1.96 * p.se)}-${pct(p.mean + 1.96 * p.se)})<br>${d3.format(",")(p.n)} theses`)
            .style("left", `${Math.min(mx + 12, width - 260)}px`).style("top", `${my + 12}px`).style("opacity", 1);
        })
        .on("mouseleave", (event) => { d3.select(event.currentTarget).attr("opacity", 0); tip.style("opacity", 0); }),
      (update) => update,
      (exit) => exit.remove())
      .transition(t).attr("cx", (p) => x(p.year)).attr("cy", (p) => y(p.mean)).attr("fill", (p) => p.colour);

    yTitle.text(DIRECTIONS.find((d) => d[0] === state.direction)[2]);
    legend.selectAll("g").data(shown.map((d) => d.set), (d) => d).join(
      (enter) => {
        const g = enter.append("g").attr("opacity", 0);
        g.append("circle").attr("r", 4).attr("cy", -4).attr("fill", (d) => COLOURS[d]);
        g.append("text").attr("x", 8).text((d) => d);
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .transition(t).attr("opacity", 1).attr("transform", (d, i) => `translate(${i * 150},0)`);
    buttons.style("background", (d) => (d[0] === state.direction ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.direction ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.direction) { state.direction = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
