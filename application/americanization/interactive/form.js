// Form of the theses, by period of five years since 1960 (index.qmd). Buttons switch between
// the share of theses written in English (French theses only) and the share of titles that
// announce several essays (both countries). The French line slides to its new values; the
// US line fades in and out.
// rows: {country, period, english, essays, n} (shares between 0 and 1, n: number of theses)

const COLOURS = { France: "#0072B2", "United States": "#D55E00" };
const VIEWS = [
  ["english", "Written in English", "Theses written in English", ["France"]],
  ["essays", "Several essays", "Titles announcing several essays", ["France", "United States"]],
];

export function formChart(d3, rows, { width = 900, alt } = {}) {
  const height = Math.min(420, Math.max(300, width * 0.45));
  const margin = { top: 36, right: 16, bottom: 30, left: 56 };
  const periods = rows.map((d) => d.period);
  const x = d3.scaleLinear().domain([d3.min(periods), d3.max(periods) + 5]).range([margin.left, width - margin.right]);
  // the same scale for the two views
  const y = d3.scaleLinear().domain([0, 0.8]).range([height - margin.bottom, margin.top]);
  const state = { view: "english" };
  const fmt = d3.format(".0%");

  const root = d3.create("div").style("font-size", "12px").style("position", "relative");
  const buttons = root.append("div").style("margin", "4px 0 6px").selectAll("button").data(VIEWS).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Line chart of the share of theses written in English, or announcing several essays, by period of five years");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);

  svg.append("g").attr("transform", `translate(0,${height - margin.bottom})`).attr("color", "#555")
    .call(d3.axisBottom(x).tickValues(d3.range(1960, 2030, 10)).tickFormat(d3.format("d")));
  svg.append("g").attr("transform", `translate(${margin.left},0)`).attr("color", "#555")
    .call(d3.axisLeft(y).ticks(4).tickFormat(fmt).tickSize(-(width - margin.left - margin.right)))
    .call((g) => g.selectAll(".tick line").attr("stroke", "#e6e6e6")).call((g) => g.select(".domain").remove());
  const yTitle = svg.append("text").attr("transform", `translate(14,${(height - margin.bottom + margin.top) / 2}) rotate(-90)`)
    .attr("text-anchor", "middle").attr("fill", "#333");
  const legend = svg.append("g").attr("transform", `translate(${margin.left},14)`);
  const layer = svg.append("g");
  // the middle of each period of five years, as in the figure of the proximity
  const mid = (d) => x(d.period + 2);

  function draw(animate) {
    const view = VIEWS.find((v) => v[0] === state.view);
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const value = (d) => d[view[0]];
    const line = d3.line().x(mid).y((d) => y(value(d)));
    const shown = view[3].map((country) => ({
      country, points: rows.filter((d) => d.country === country).sort((a, b) => a.period - b.period),
    }));

    const series = layer.selectAll("g.series").data(shown, (d) => d.country).join(
      (enter) => {
        const g = enter.append("g").attr("class", "series").attr("opacity", 0);
        g.append("path").attr("fill", "none").attr("stroke-width", 2.2).attr("stroke", (d) => COLOURS[d.country]);
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove());
    series.transition(t).attr("opacity", 1);
    series.select("path").transition(t).attr("d", (d) => line(d.points));
    series.selectAll("circle").data((d) => d.points, (p) => p.period).join(
      (enter) => enter.append("circle").attr("r", 4).attr("cx", mid).attr("cy", (p) => y(value(p)))
        .attr("fill", (p) => COLOURS[p.country])
        .on("mousemove", (event, p) => {
          const [mx, my] = d3.pointer(event, root.node());
          const end = p.period === 2020 ? 2025 : p.period + 4;
          tip.html(`<strong>${p.country === "France" ? "French" : "US"} theses, ${p.period}-${end}</strong><br>` +
            `${p.country === "France" ? `${fmt(p.english)} written in English, ` : ""}${fmt(p.essays)} announcing several essays<br>${d3.format(",")(p.n)} theses`)
            .style("left", `${Math.min(mx + 12, width - 280)}px`).style("top", `${my + 12}px`).style("opacity", 1);
        })
        .on("mouseleave", () => tip.style("opacity", 0)),
      (update) => update,
      (exit) => exit.remove())
      .transition(t).attr("cx", mid).attr("cy", (p) => y(value(p)));

    // the title of the axis fades out, changes, and fades in
    yTitle.transition(t).duration(animate ? 300 : 0).attr("opacity", 0)
      .transition().duration(animate ? 500 : 0).attr("opacity", 1)
      .on("start", function () { d3.select(this).text(view[2]); });
    legend.selectAll("g").data(view[3], (d) => d).join(
      (enter) => {
        const g = enter.append("g").attr("opacity", 0);
        g.append("circle").attr("r", 4).attr("cy", -4).attr("fill", (d) => COLOURS[d]);
        g.append("text").attr("x", 8).text((d) => (d === "France" ? "French theses" : "US theses"));
        return g;
      },
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .attr("transform", (d, i) => `translate(${i * 130},0)`)
      .transition(t).attr("opacity", 1);
    buttons.style("background", (d) => (d[0] === state.view ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.view ? "#fff" : "#000"));
  }
  buttons.on("click", (event, d) => { if (d[0] !== state.view) { state.view = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
