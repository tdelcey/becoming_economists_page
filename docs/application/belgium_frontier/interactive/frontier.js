// "Move the frontier yourself" (index.qmd): a slider chooses the lowest score of economics a thesis
// must have to be kept. On the left, the theses kept in each period; on the right, for each topic (or
// university), the theses kept, in front of those of the whole net (grey). Rows keep their order when
// the frontier moves, so that each one can be followed.
// theses: [{score, period, topic, university}]; the counts are made in the browser.

const KEPT = "#0072B2", NET = "#D9D9D9";
const STEPS = [0, 0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.98, 0.99, 0.995, 0.999];
const VIEWS = [["topic", "Topics"], ["university", "Universities"]];

export function frontierChart(d3, theses, { width = 900, start = 0.9, alt } = {}) {
  const narrow = width < 700;
  const leftWidth = narrow ? width : Math.round(width * 0.36), rightWidth = narrow ? width : width - leftWidth - 24;
  const rowHeight = 20, num = d3.format(","), pct = d3.format(".0%");
  const state = { step: STEPS.indexOf(start), view: "topic" };
  const kept = (d) => d.score >= STEPS[state.step];

  const root = d3.create("div").style("font-size", "12px").style("text-align", "left");
  const controls = root.append("div").style("margin-bottom", "8px").style("font-size", "14px");
  const label = controls.append("label").style("display", "block");
  const text = label.append("div").attr("aria-live", "polite");
  const slider = label.append("input").attr("type", "range").attr("min", 0).attr("max", STEPS.length - 1).attr("step", 1)
    .attr("aria-label", "Lowest score kept").property("value", state.step).style("width", `${Math.min(width, 520)}px`)
    .on("input", (event) => { state.step = +event.target.value; draw(); });
  controls.append("div").style("display", "flex").style("justify-content", "space-between").style("width", `${Math.min(width, 520)}px`)
    .style("color", "#555").style("font-size", "12px").html("<span>← wide net</span><span>core of economics →</span>");
  const buttons = root.append("div").style("margin", "4px 0 8px").selectAll("button").data(VIEWS).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px")
    .on("click", (event, d) => { state.view = d[0]; draw(); });
  const panels = root.append("div").style("display", "flex").style("flex-wrap", "wrap").style("gap", "24px").attr("role", "img")
    .attr("aria-label", alt ?? "Theses kept by period and by topic for a chosen score");

  const heading = (svg, words) => svg.append("text").attr("x", 0).attr("y", 13).attr("font-weight", "bold").attr("fill", "#222").text(words);
  const time = panels.append("svg").attr("width", leftWidth).attr("height", 300);
  const rows = panels.append("svg").attr("width", rightWidth);

  // Left: theses by period
  heading(time, "Theses kept, by period of five years");
  const periods = d3.sort(new Set(theses.map((d) => d.period)));
  const all = d3.rollup(theses, (v) => v.length, (d) => d.period);
  const px = d3.scaleBand(periods, [36, leftWidth - 4]).padding(0.15), py = d3.scaleLinear([0, d3.max(all.values())], [262, 34]).nice();
  time.append("g").attr("transform", "translate(36,0)").attr("color", "#666").call(d3.axisLeft(py).ticks(4).tickSizeOuter(0)).call((g) => g.select(".domain").remove());
  time.append("g").attr("transform", "translate(0,264)").attr("color", "#666")
    .call(d3.axisBottom(px).tickValues(periods.filter((d) => d % 10 === 0)).tickFormat((d) => (d === periods[0] ? `≤${d + 4}` : d)).tickSizeOuter(0));
  time.append("g").selectAll("rect").data(periods).join("rect").attr("x", px).attr("width", px.bandwidth())
    .attr("y", (d) => py(all.get(d))).attr("height", (d) => 262 - py(all.get(d))).attr("fill", NET);
  const timeBars = time.append("g").selectAll("rect").data(periods).join("rect").attr("x", px).attr("width", px.bandwidth()).attr("fill", KEPT);
  timeBars.append("title");

  function draw() {
    const chosen = theses.filter(kept), limit = STEPS[state.step];
    text.html(`${limit === 0 ? "<strong>The whole net</strong>" : `Score of at least <strong>${limit}</strong>`}: ` +
      `<strong>${num(chosen.length)}</strong> theses out of ${num(theses.length)} (${pct(chosen.length / theses.length)})`);
    slider.attr("aria-valuetext", `score of at least ${limit}, ${chosen.length} theses`);
    buttons.style("background", (d) => (d[0] === state.view ? "#333" : "#fff")).style("color", (d) => (d[0] === state.view ? "#fff" : "#000"));

    const inPeriod = d3.rollup(chosen, (v) => v.length, (d) => d.period);
    timeBars.attr("y", (d) => py(inPeriod.get(d) ?? 0)).attr("height", (d) => 262 - py(inPeriod.get(d) ?? 0));
    timeBars.select("title").text((d) => `${d}-${d + 4}: ${num(inPeriod.get(d) ?? 0)} theses kept out of ${num(all.get(d))}`);

    // Right: one row per topic or university, ordered by the share of theses with a score of at least 0.9
    const groups = d3.groups(theses.filter((d) => d[state.view]), (d) => d[state.view]).map(([name, v]) =>
      ({ name, n: v.length, kept: v.filter(kept).length, core: d3.mean(v, (d) => d.score >= 0.9) }));
    groups.sort((a, b) => d3.descending(a.core, b.core));
    const names = Math.min(250, rightWidth * 0.42), bottom = 26 + groups.length * rowHeight;
    const x = d3.scaleLinear([0, d3.max(groups, (d) => d.n)], [names + 8, rightWidth - 46]);
    rows.attr("height", bottom + 8).selectAll("*").remove();
    heading(rows, state.view === "topic" ? "Theses kept, by topic, and share of the topic kept" : "Theses kept, by university, and share kept");
    const g = rows.append("g").selectAll("g").data(groups).join("g").attr("transform", (d, i) => `translate(0,${26 + i * rowHeight})`);
    g.append("text").attr("x", names).attr("y", 13).attr("text-anchor", "end").attr("fill", "#222").text((d) => d.name);
    g.append("rect").attr("x", x(0)).attr("y", 2).attr("height", rowHeight - 5).attr("width", (d) => x(d.n) - x(0)).attr("fill", NET);
    g.append("rect").attr("x", x(0)).attr("y", 2).attr("height", rowHeight - 5).attr("width", (d) => x(d.kept) - x(0)).attr("fill", KEPT);
    g.append("text").attr("x", (d) => x(d.n) + 5).attr("y", 13).attr("fill", "#444").text((d) => pct(d.kept / d.n));
    g.append("title").text((d) => `${d.name}: ${num(d.kept)} theses kept out of ${num(d.n)}`);
  }
  draw();
  return root.node();
}
