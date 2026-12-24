// "Careers across the border" (index.qmd): from the university of the thesis (left) to the main
// university of supervision (right), one panel per direction, one band per person, same scale in both.
// The panels are one above the other, each with its list just below, of a fixed height so that the page does not move.
// Hovering over a university or a band (or focusing it with the keyboard) highlights the persons concerned
// and lists them below; a click keeps the selection, so that the links of the list can be followed.
// persons: [{id, name, from, trained, main, thesis_year, thesis_place, places, n, years}]

const LAST = "Other universities";
const BAND = 11, GAP = 12, NODE = 9, TOP = 34; // pixels: height of a person, space between universities, width of a node

export function flowChart(d3, persons, { width = 900, colours, alt } = {}) {
  const panelWidth = Math.min(width, 800);
  const labels = Math.min(142, panelWidth * 0.36);
  let pinned = null;

  const root = d3.create("div").style("text-align", "left").style("font-size", "14px");
  const details = {}; // the list of each panel

  // Universities of one side, from the largest to the smallest, "Other universities" last, with their position
  function nodes(data, side) {
    const list = d3.rollups(data, (v) => v.length, (d) => d[side]).map(([name, n]) => ({ name, n, side }));
    list.sort((a, b) => (a.name === LAST) - (b.name === LAST) || b.n - a.n || d3.ascending(a.name, b.name));
    return list;
  }
  const place = (list, height) => {
    let y = TOP + (height - (d3.sum(list, (d) => d.n) * BAND + (list.length - 1) * GAP)) / 2;
    list.forEach((d) => { d.y = y; y += d.n * BAND + GAP; });
  };
  const directions = [["France", "Thesis in France, supervision in Belgium"], ["Belgium", "Thesis in Belgium, supervision in France"]]
    .map(([from, title]) => {
      const data = persons.filter((d) => d.from === from).map((d) => ({ ...d }));
      return { from, title, data, left: nodes(data, "trained"), right: nodes(data, "main") };
    });
  const inner = (d) => d.data.length * BAND + (Math.max(d.left.length, d.right.length) - 1) * GAP;

  directions.forEach((direction) => {
    const { from, title, data, left, right } = direction;
    const own = inner(direction);
    place(left, own); place(right, own);
    // Position of each person in the two universities: in the order of the opposite side, so that bands cross as little as possible
    const rank = (list) => new Map(list.map((d, i) => [d.name, i]));
    const l = rank(left), r = rank(right);
    const put = (list, side, other, key) => list.forEach((node) => {
      data.filter((d) => d[side] === node.name).sort((a, b) => other.get(a[side === "trained" ? "main" : "trained"]) - other.get(b[side === "trained" ? "main" : "trained"]) || d3.ascending(a.name, b.name))
        .forEach((d, i) => { d[key] = node.y + (i + 0.5) * BAND; });
    });
    put(left, "trained", r, "y0"); put(right, "main", l, "y1");

    const svg = root.append("svg").style("display", "block").attr("width", panelWidth).attr("height", TOP + own + 8)
      .attr("role", "group").attr("aria-label", `${title}. ${alt ?? ""}`);
    svg.append("text").attr("x", 0).attr("y", 16).attr("font-weight", "bold").attr("font-size", 15).attr("fill", "#222").text(title);
    const x0 = labels, x1 = panelWidth - labels;
    svg.append("g").attr("fill", "none").selectAll("path").data(data).join("path").attr("class", "band")
      .attr("d", (d) => d3.linkHorizontal()({ source: [x0 + NODE, d.y0], target: [x1 - NODE, d.y1] }))
      .attr("stroke", colours[from]).attr("stroke-width", BAND - 1.5).attr("stroke-opacity", 0.5).style("cursor", "pointer")
      .on("pointerenter", (event, d) => show([d])).on("pointerleave", () => show(null))
      .on("click", (event, d) => pin([d]));

    const node = svg.append("g").selectAll("g").data([...left, ...right]).join("g").attr("class", "node")
      .attr("tabindex", 0).attr("role", "button").style("cursor", "pointer")
      .attr("aria-label", (d) => `${d.name}: ${d.n} persons, ${d.side === "trained" ? "thesis" : "supervision"}`);
    const isLeft = (d) => d.side === "trained";
    node.append("rect").attr("x", (d) => (isLeft(d) ? 0 : x1 - NODE)).attr("y", (d) => d.y - GAP / 2).attr("width", labels + NODE)
      .attr("height", (d) => d.n * BAND + GAP).attr("fill", "transparent"); // larger area to point at
    node.append("rect").attr("x", (d) => (isLeft(d) ? x0 : x1 - NODE)).attr("y", (d) => d.y).attr("width", NODE)
      .attr("height", (d) => d.n * BAND).attr("fill", "#444");
    node.append("text").attr("x", (d) => (isLeft(d) ? x0 - 7 : x1 + 7)).attr("y", (d) => d.y + (d.n * BAND) / 2).attr("dy", "0.35em")
      .attr("text-anchor", (d) => (isLeft(d) ? "end" : "start")).attr("fill", "#222").attr("font-size", 14)
      .text((d) => `${d.name === LAST ? "Others" : d.name} (${d.n})`);
    const of = (d) => data.filter((p) => p[d.side] === d.name);
    node.on("pointerenter focus", (event, d) => show(of(d), d)).on("pointerleave blur", () => show(null))
      .on("click", (event, d) => pin(of(d), d))
      .on("keydown", (event, d) => { if (event.key === "Enter" || event.key === " ") { event.preventDefault(); pin(of(d), d); } });
    details[from] = root.append("div").attr("aria-live", "polite").attr("tabindex", -1).style("height", "10.5em").style("overflow-y", "auto")
      .style("margin", "2px 0 26px").style("padding", "4px 12px").style("border-left", "3px solid #ccc");
  });

  // Highlight and list: the persons under the pointer, else those kept by a click, else nobody
  function show(chosen, node) {
    if (!chosen && pinned) [chosen, node] = pinned;
    const ids = new Set((chosen ?? []).map((d) => d.id + d.from));
    root.selectAll(".band").attr("stroke-opacity", (d) => (!chosen ? 0.5 : ids.has(d.id + d.from) ? 0.9 : 0.12));
    const universities = new Set((chosen ?? []).flatMap((d) => [`trained${d.from}${d.trained}`, `main${d.from}${d.main}`]));
    const from = chosen?.[0]?.from;
    root.selectAll(".node").attr("opacity", (d) => (!chosen || universities.has(`${d.side}${from}${d.name}`) ? 1 : 0.35));
    Object.entries(details).forEach(([country, box]) => {
      box.selectAll("*").remove();
      box.style("border-color", country === from ? colours[from] : "#ccc");
      if (country !== from) box.append("span").style("color", "#555")
        .text("Point at a university or a band to see who they are; click to keep the selection. Each band is one person.");
    });
    if (!chosen) return;
    const box = details[from], many = (n, word) => `${n} ${word}${n > 1 ? "s" : ""}`;
    const theses = (n) => (n > 1 ? `${n} theses` : "1 thesis");
    if (node) box.append("div").style("font-weight", "bold").style("margin-bottom", "3px")
      .text(node.side === "trained"
        ? `${node.name}: ${many(node.n, "person")} defended here, then supervised in ${from === "France" ? "Belgium" : "France"}`
        : `${node.name}: ${many(node.n, "person")} supervised here after a thesis in ${from}`);
    const list = box.append("div").style("columns", panelWidth > 560 && chosen.length > 3 ? "2" : "1").style("column-gap", "24px");
    // the university under the pointer is not repeated on each line
    const known = node && node.name !== LAST ? node.side : null;
    d3.sort(chosen, (d) => -d.n, (d) => d.name).forEach((d) => {
      const line = list.append("div").style("break-inside", "avoid").style("margin-bottom", "2px");
      line.append("a").attr("href", `https://www.idref.fr/${d.id}`).attr("target", "_blank").attr("rel", "noopener").text(d.name);
      const thesis = known === "trained" ? `thesis ${d.thesis_year}` : `${d.thesis_place}, ${d.thesis_year}`;
      line.append("span").text(`: ${thesis} → ${known === "main" ? "" : `${d.places}, `}${theses(d.n)} (${d.years})`);
    });
  }
  function pin(chosen, node) {
    const same = pinned && pinned[0].length === chosen.length && pinned[0].every((d, i) => d.id === chosen[i].id);
    pinned = same ? null : [chosen, node];
    show(chosen, node);
    if (same) show(null);
  }
  show(null);
  return root.node();
}
