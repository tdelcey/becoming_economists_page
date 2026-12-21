// Figure of the words specific to each country inside nine topics (index.qmd): the score
// (log-odds ratio) of the 7 most French and the 7 most American words of each topic. Buttons
// choose the class of topics (mostly French, shared, mostly American); when it changes, the
// bars and the words move to their new place.
// rows: {class, label, side ("France" or "United States"), word, value, n_fr, n_us};
// American values are negative: their bars point to the left.

const COLOURS = { France: "#0072B2", "United States": "#D55E00" };
const CLASSES = [["Mostly French", "Mostly French topics"], ["Shared", "Shared topics"], ["Mostly American", "Mostly American topics"]];

export function wordsChart(d3, rows, { width = 900, alt } = {}) {
  const labelsOf = (cls) => [...new Set(rows.filter((d) => d.class === cls).map((d) => d.label))];
  const labels = labelsOf("Shared"); // the positions of the panels are taken by the topics of the class shown
  const columns = width < 640 ? 1 : 3;
  const panelWidth = width / columns, rowHeight = 17, top = 26, perPanel = 14;
  const panelHeight = top + perPanel * rowHeight + 18;
  const wordWidth = 92; // room for the words, at the left of each panel
  const height = Math.ceil(labels.length / columns) * panelHeight + 34;
  const state = { cls: "Shared" };

  const root = d3.create("div").style("font-size", "12px");
  const buttons = root.append("div").style("margin", "4px 0 8px").selectAll("button").data(CLASSES).join("button")
    .text((d) => d[1]).style("margin-right", "6px").style("padding", "3px 10px").style("border-radius", "4px")
    .style("border", "1px solid #bbb").style("cursor", "pointer").style("font-size", "13px");
  const legend = root.append("div").style("color", "#444").style("margin-bottom", "4px");
  const svg = root.append("svg").attr("width", width).attr("height", height)
    .attr("role", "img").attr("aria-label", alt ?? "Bar charts of the words most specific to French and American titles in nine topics of a class");
  const tip = root.append("div").style("position", "absolute").style("pointer-events", "none").style("background", "#fff")
    .style("border", "1px solid #ccc").style("border-radius", "4px").style("padding", "4px 8px").style("opacity", 0);
  root.style("position", "relative");

  const panels = svg.selectAll("g.panel").data(labels).join("g").attr("class", "panel")
    .attr("transform", (d, k) => `translate(${(k % columns) * panelWidth},${Math.floor(k / columns) * panelHeight})`);
  const titles = panels.append("text").attr("x", wordWidth).attr("y", 14).attr("font-weight", "bold");
  const x = d3.scaleLinear().range([wordWidth + 4, panelWidth - 14]);
  const zero = panels.append("line").attr("y1", top - 4).attr("y2", top + perPanel * rowHeight).attr("stroke", "#666");
  const axes = panels.append("g").attr("transform", `translate(0,${top + perPanel * rowHeight + 2})`).attr("color", "#666");
  // legend of the score: an arrow to each side, in the colour of the country
  const scoreLegend = svg.append("g").attr("transform", `translate(${width / 2},${height - 8})`).attr("font-weight", "bold");
  scoreLegend.append("text").attr("text-anchor", "middle").attr("fill", "#333").attr("font-weight", "normal").text("Score");
  scoreLegend.append("text").attr("x", -28).attr("text-anchor", "end").attr("fill", COLOURS["United States"]).text("← more American");
  scoreLegend.append("text").attr("x", 28).attr("fill", COLOURS.France).text("more French →");
  const bars = panels.append("g"), words = panels.append("g");

  // the same scale for the three classes: bars can be compared from one class to the next
  x.domain(d3.extent([0, ...rows.map((d) => Math.abs(d.value)), ...rows.map((d) => -Math.abs(d.value))])).nice();
  const position = new Map(); // place of each word, in its panel: French words from the top
  for (const label of new Set(rows.map((d) => d.label))) {
    const fr = rows.filter((d) => d.label === label && d.side === "France").sort((a, b) => b.value - a.value);
    const us = rows.filter((d) => d.label === label && d.side !== "France").sort((a, b) => b.value - a.value);
    [...fr, ...us].forEach((d, i) => position.set(d, top + i * rowHeight));
  }

  function draw(animate) {
    const shownLabels = labelsOf(state.cls);
    const t = svg.transition().duration(animate ? 800 : 0).ease(d3.easeCubicInOut);
    const key = (d) => d.label + "|" + d.side + "|" + d.word;
    // panel k shows the k-th topic of the class
    const inPanel = (label, k) => rows.filter((d) => d.label === shownLabels[k]);
    const v = (d) => d.value;

    // the names of the topics fade out, change, and fade in
    titles.transition(t).duration(animate ? 300 : 0).attr("opacity", 0)
      .transition().duration(animate ? 500 : 0).attr("opacity", 1)
      .on("start", function (d, k) { d3.select(this).text(shownLabels[k] ?? ""); });
    bars.selectAll("rect").data((label, k) => inPanel(label, k), key).join(
      (enter) => enter.append("rect").attr("opacity", 0).attr("x", x(0)).attr("width", 0)
        .attr("y", (d) => position.get(d) + 2).attr("height", rowHeight - 4).attr("fill", (d) => COLOURS[d.side])
        .on("mousemove", (event, d) => {
          const [mx, my] = d3.pointer(event, root.node());
          tip.html(`<strong>${d.word}</strong>: ${d.n_fr} times in French titles, ${d.n_us} in American titles`)
            .style("left", `${mx + 12}px`).style("top", `${my + 12}px`).style("opacity", 1);
        })
        .on("mouseleave", () => tip.style("opacity", 0)),
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).attr("x", x(0)).attr("width", 0).remove())
      .transition(t).attr("opacity", 1).attr("y", (d) => position.get(d) + 2)
      .attr("x", (d) => x(Math.min(0, v(d)))).attr("width", (d) => Math.abs(x(v(d)) - x(0)));

    words.selectAll("text").data((label, k) => inPanel(label, k), key).join(
      (enter) => enter.append("text").attr("opacity", 0).attr("x", wordWidth - 4).attr("text-anchor", "end")
        .attr("y", (d) => position.get(d) + rowHeight - 5),
      (update) => update,
      (exit) => exit.transition(t).attr("opacity", 0).remove())
      .text((d) => d.word)
      .transition(t).attr("opacity", 1).attr("y", (d) => position.get(d) + rowHeight - 5);

    buttons.style("background", (d) => (d[0] === state.cls ? "#333" : "#fff"))
      .style("color", (d) => (d[0] === state.cls ? "#fff" : "#000"));
  }
  zero.attr("x1", x(0)).attr("x2", x(0));
  axes.call(d3.axisBottom(x).ticks(4).tickSizeOuter(0).tickFormat((d) => Math.abs(d)));
  legend.text("Blue: words more frequent in French titles; orange: in American titles. Hover a bar to see the counts.");
  buttons.on("click", (event, d) => { if (d[0] !== state.cls) { state.cls = d[0]; tip.style("opacity", 0); draw(true); } });
  draw(false);
  return root.node();
}
