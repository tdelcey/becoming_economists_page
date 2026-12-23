// Overlap between the topics of French and US theses, on a moving window of ten years (index.qmd): all the
// French theses, and the French theses split by language, each compared with all the US
// theses of the same years. With several views, buttons choose the view; each set of theses
// keeps its line from one view to the next: the line slides to its new values.
// rows: {view, set, year, overlap, se, n_fr, n_us} (Morisita's index and its jackknife standard error;
// year: middle of the window, from year - 5 to year + 4). The dots are hidden and appear on hover.

const VIEWS = [
  ["language", "French theses by language", "French theses, by language, compared with all the US theses"],
];
const COLOURS = { "All French theses": "#737373", "Written in French": "#0072B2", "Written in English": "#CC79A7" };

export function overlapChart(d3, rows, { width = 900, alt } = {}) {
  const height = Math.min(440, Math.max(320, width * 0.5));
  const margin = { top: 40, right: 16, bottom: 30, left: 56 };
  const x = d3.scaleLinear().domain(d3.extent(rows, (d) => d.year)).range([margin.left + 10, width - margin.right - 10]);
  // the same scale for all the views, wide enough for every interval
  const low = Math.floor(10 * d3.min(rows, (d) => d.overlap - 1.96 * d.se)) / 10;
  const y = d3.scaleLinear().domain([Math.min(low, 0.3), 1]).range([height - margin.bottom, margin.top]);
  const state = { view: VIEWS[0][0] };
  const fmt = d3.format(".2f");

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 6px").selectAll("button").data(VIEWS.length > 1 ? VIEWS : []).join("button")
    .text((d) => d[1]).style("margin", "0 6px 4px 0").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Line chart of the overlap between the topics of French and US theses, on a moving window of ten years");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  svg.append("g").attr("transform", `translate(0,${height - margin.bottom})`).attr("color", "#555")
    .call(d3.axisBottom(x).tickValues(d3.range(1930, 2030, 10)).tickFormat(d3.format("d")));
  svg.append("g").attr("transform", `translate(${margin.left},0)`).attr("color", "#555")
    .call(d3.axisLeft(y).ticks(5).tickFormat(d3.format(".1f")).tickSize(-(width - margin.left - margin.right)))
    .call((g) => g.selectAll(".tick line").attr("stroke", "#e6e6e6")).call((g) => g.select(".domain").remove());
  svg.append("text").attr("transform", `translate(14,${(height - margin.bottom + margin.top) / 2}) rotate(-90)`)
    .attr("text-anchor", "middle").attr("fill", "#333").text("Overlap (1: same distribution)");
  const subtitle = svg.append("text").attr("x", margin.left).attr("y", 12).attr("font-weight", "bold");
  const legend = svg.append("g").attr("transform", `translate(${margin.left},30)`);
  const layer = svg.append("g");

  const line = d3.line().x((d) => x(d.year)).y((d) => y(d.overlap));
  const band = d3.area().x((d) => x(d.year)).y0((d) => y(d.overlap - 1.96 * d.se)).y1((d) => y(d.overlap + 1.96 * d.se));

  function draw(animate) {
    const view = VIEWS.find((v) => v[0] === state.view);
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const shown = d3.groups(rows.filter((d) => d.view === state.view), (d) => d.set)
      .map(([set, points]) => ({ set, points: points.sort((a, b) => a.year - b.year) }))
      .sort((a, b) => Object.keys(COLOURS).indexOf(a.set) - Object.keys(COLOURS).indexOf(b.set));

    const series = layer.selectAll("g.series").data(shown, (d) => d.set).join(
      (enter) => {
        const g = enter.append("g").attr("class", "series").attr("opacity", 0);
        g.append("path").attr("class", "band").attr("stroke", "none").attr("fill-opacity", 0.15).attr("fill", (d) => COLOURS[d.set]);
        g.append("path").attr("class", "line").attr("fill", "none").attr("stroke-width", 2.2).attr("stroke", (d) => COLOURS[d.set]);
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove());
    series.transition(t).attr("opacity", 1);
    // the paths of a line have the same years in every view: they can slide point by point
    series.select("path.band").transition(t).attr("d", (d) => band(d.points));
    series.select("path.line").transition(t).attr("d", (d) => line(d.points));
    series.selectAll("circle").data((d) => d.points, (p) => p.year).join(
      (enter) => enter.append("circle").attr("r", 5).attr("opacity", 0).attr("cx", (p) => x(p.year)).attr("cy", (p) => y(p.overlap))
        .attr("fill", (p) => COLOURS[p.set])
        .on("mousemove", (event, p) => {
          const [mx, my] = d3.pointer(event, root.node());
          d3.select(event.currentTarget).attr("opacity", 1);
          tip.html(`<strong>${p.set}, ${p.year - 5}-${p.year + 4}</strong><br>Overlap ${fmt(p.overlap)} ` +
            `(95% interval ${fmt(p.overlap - 1.96 * p.se)}-${fmt(p.overlap + 1.96 * p.se)})<br>` +
            `${d3.format(",")(p.n_fr)} French and ${d3.format(",")(p.n_us)} US theses`)
            .style("left", `${Math.min(mx + 12, width - 280)}px`).style("top", `${my + 12}px`).style("opacity", 1);
        })
        .on("mouseleave", (event) => { d3.select(event.currentTarget).attr("opacity", 0); tip.style("opacity", 0); }),
      (update) => update,
      (exit) => exit.remove())
      .transition(t).attr("cx", (p) => x(p.year)).attr("cy", (p) => y(p.overlap));

    // the subtitle fades out, changes, and fades in
    subtitle.transition(t).duration(animate ? 300 : 0).attr("opacity", 0)
      .transition().duration(animate ? 500 : 0).attr("opacity", 1)
      .on("start", function () { d3.select(this).text(view[2]); });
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
    buttons.style("background", (d) => (d[0] === state.view ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.view ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.view) { state.view = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
