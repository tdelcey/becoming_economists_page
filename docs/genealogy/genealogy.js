// Genealogy of the thesis supervisors (data: prepare_genealogy.R). Three views:
// all the families around a circle, the time running from the centre to the edge; one family
// from left to right, with the names; and, after a click on a supervisor, all their students,
// whether or not they supervised (loadStudents, a function: the file is read at the first click).
// Used in index.html, which passes d3.

const COLOURS = { male: "#0072B2", female: "#D55E00", unknown: "#767676" };
const GENDERS = { male: "Man", female: "Woman", unknown: "Gender unknown" };
// Milliseconds; no animation for the readers who ask their system for none
const STILL = typeof matchMedia !== "undefined" && matchMedia("(prefers-reduced-motion: reduce)").matches;
const ZOOM_TIME = STILL ? 0 : 800, GROW_TIME = STILL ? 0 : 400;
const LINK = "#b5b5b5", INK = "#222", MUTED = "#666";

const ISSUES = "https://codeberg.org/tdelcey/becoming_economists/issues/new";
const CSS = `
.ge-root { position: relative; font-size: 13px; line-height: 1.4; font-family: "Source Sans 3", system-ui, sans-serif; }
.ge-controls, .ge-legend { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; margin: 4px 0 8px; }
.ge-controls button, .ge-controls select, .ge-controls input { font: inherit; border: 1px solid #bbb; background: #fff;
  border-radius: 4px; padding: 3px 10px; max-width: 300px; }
.ge-controls button { cursor: pointer; }
.ge-controls .ge-reset { border-color: #b3261e; background: #c62828; color: #fff; font-weight: 700; }
.ge-controls .ge-reset:hover { background: #a31515; }
.ge-controls .ge-issue { border: 1px solid #c79100; border-radius: 4px; padding: 3px 12px; background: #ffd54a; color: #222;
  font-weight: 700; text-decoration: none; }
.ge-controls .ge-issue:hover { background: #ffc400; }
.ge-finder { position: relative; }
.ge-found { position: absolute; z-index: 5; top: 100%; left: 0; min-width: 100%; background: #fff; border: 1px solid #bbb;
  border-radius: 4px; box-shadow: 0 2px 8px rgba(0,0,0,.15); }
.ge-found div { padding: 5px 10px; color: #666; }
.ge-controls .ge-found button { display: block; width: 100%; max-width: none; border: 0; text-align: left; white-space: nowrap; }
.ge-found button:hover, .ge-found button:focus { background: #eee; }
.ge-controls button.active { background: #333; color: #fff; border-color: #333; }
.ge-legend { font-size: 12px; color: #444; }
.ge-legend, .ge-bar { display: inline-flex; margin: 0 24px 6px 0; }
.ge-legend span { display: inline-flex; align-items: center; gap: 5px; }
.ge-stage { outline: 1px solid #e5e5e5; outline-offset: -1px; border-radius: 4px; overflow-x: auto; overflow-y: hidden; }
.ge-stage svg { display: block; max-width: 100%; height: auto; font-family: inherit; }
.ge-stage .node { cursor: pointer; outline: none; }
.ge-stage .label { font-size: 12px; fill: ${INK}; paint-order: stroke; stroke: #fff; stroke-width: 3.5px; stroke-linejoin: round; }
.ge-stage .year { font-size: 11px; fill: ${MUTED}; }
.ge-stage .dim { opacity: .12; }
.ge-stage .searched .dim { opacity: .4; }
.ge-stage .link.on { stroke: #333; stroke-width: 2px; }
.ge-tip { position: fixed; pointer-events: none; background: #fff; border: 1px solid #ccc; border-radius: 4px; opacity: 0;
  padding: 8px 10px; width: 310px; text-align: left; box-shadow: 0 2px 8px rgba(0,0,0,.15); font-size: 12px; z-index: 10; }
.ge-bar { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; margin: 0 0 8px; min-height: 28px; }
.ge-bar strong { font-size: 15px; }
.ge-thesis { flex-basis: 100%; color: #555; }
.ge-bar button { font: inherit; border: 1px solid #bbb; background: #fff; border-radius: 4px; padding: 2px 9px; cursor: pointer; }
.ge-tip .title { white-space: pre-line; color: #555; font-style: italic; }
`;

// What is shown (rows in data.nodes), kept when the figure is drawn again for another window;
// minimum: theses supervised by the families of the circle
const saved = { family: null, selected: null, person: null, student: null, minimum: 50 };
let opened = false; // the address is read when the page opens, then by the back button of the browser
let reading = false; // the view comes from the address: no new step in the history
let goBack = null; // of the last figure drawn
window.addEventListener("popstate", () => goBack?.());
let studentsOf = null; // rows of students.json, by supervisor
let onlyStudents = []; // those who never supervised, for the search

export function genealogy(d3, data, loadStudents, { width = 900, height = width } = {}) { // height: of the circle
  // ---------------- the trees ----------------
  const columns = Object.keys(data.nodes);
  const nodes = data.nodes.name.map((_, i) => {
    const node = { i, children: [], companions: [], parent: null, others: [], othersOf: [] };
    columns.forEach((c) => { node[c] = data.nodes[c][i]; });
    return node;
  });
  const links = data.links.from.map((from, i) =>
    ({ source: nodes[from], target: nodes[data.links.to[i]], main: data.links.main[i] }));
  links.forEach(({ source, target, main }) => {
    if (main) { source.children.push(target); target.parent = source; }
    else { target.others.push(source); source.othersOf.push(target); }
  });
  // A co-supervisor without a tree of their own is drawn next to their student
  const isCompanion = (n) => !n.parent && n.children.length === 0 && n.othersOf.length > 0;
  nodes.filter(isCompanion).forEach((n) => n.othersOf[0].companions.push(n));
  nodes.forEach((n) => n.children.sort((a, b) => a.position - b.position));

  // One row per leaf or companion; a parent is in the middle of its children
  function place(node, family, rows) {
    node.family = family;
    family.members.push(node);
    node.companions.forEach((c) => { c.family = family; family.members.push(c); c.row = rows.next++; });
    node.children.forEach((c) => place(c, family, rows));
    node.row = node.children.length ? (node.children[0].row + node.children.at(-1).row) / 2 : rows.next++;
  }
  const families = nodes.filter((n) => !n.parent && !isCompanion(n)).map((root) => {
    const family = { root, members: [] };
    const rows = { next: 0 };
    place(root, family, rows);
    family.rows = rows.next;
    return family;
  }).sort((a, b) => b.root.family_theses - a.root.family_theses || a.root.name.localeCompare(b.root.name, "fr"));

  // A supervisor without any student who supervised: a family of one, shown by their students
  const isAlone = (family) => family.members.length === 1;

  const lineage = (node) => {
    const set = new Set([node, ...node.others, ...node.othersOf]);
    for (let n = node.parent; n; n = n.parent) set.add(n);
    const down = (n) => n.children.forEach((c) => { set.add(c); down(c); });
    down(node);
    return set;
  };

  // ---------------- page elements ----------------
  const state = { family: null, selected: null, person: null };
  const root = d3.create("div").attr("class", "ge-root");
  root.append("style").text(CSS);
  const controls = root.append("div").attr("class", "ge-controls");
  const allButton = controls.append("button").text("All families").on("click", () => show(null, null));
  const select = controls.append("select").attr("aria-label", "Choose a family");
  select.append("option").attr("value", "").text("Choose a family…");
  select.selectAll("option.f").data(families.filter((f) => f.root.family_theses >= 10)).join("option").attr("class", "f").attr("value", (_, i) => i)
    .text((f) => `${f.root.name} (${f.root.family_theses} theses)`);
  select.on("change", function () { show(this.value === "" ? null : families[+this.value], null); });

  // Homonyms are told apart by their years
  const searchLabel = (n) => `${n.name} (${n.thesis_year ? `thesis ${n.thesis_year}` : `supervised ${n.first_supervised === n.last_supervised ? n.first_supervised : `${n.first_supervised}–${n.last_supervised}`}`})`;
  // Accents, case and hyphens are ignored; the words can be in any order
  const plain = (text) => text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
  const keys = nodes.map((n) => plain(n.name));
  const finder = controls.append("span").attr("class", "ge-finder");
  const search = finder.append("input").attr("type", "search").attr("size", 30).attr("autocomplete", "off")
    .attr("placeholder", "Find a person…").attr("aria-label", "Find a supervisor or a student");
  const found = finder.append("div").attr("class", "ge-found").attr("aria-live", "polite").style("display", "none");
  const closeSearch = () => found.style("display", "none");
  const choose = (node) => { closeSearch(); search.property("value", node.name); show(node.family, node); };
  // A student who never supervised has no place in the trees: their supervisor is opened, and the
  // student highlighted. With several supervisors, one line for each
  const chooseStudent = (s) => { closeSearch(); search.property("value", s.name); showPerson(nodes[s.from], s); };
  let studentsFailed = false;
  function suggest() {
    // The file of the students is read at the first search; until then, supervisors only
    const waiting = !studentsOf && !studentsFailed;
    if (waiting) {
      readAllStudents().catch(() => { studentsFailed = true; })
        .then(() => { if (document.activeElement === search.node()) suggest(); });
    }
    const words = plain(search.property("value")).split(" ").filter(Boolean);
    const matches = words.length ? nodes.filter((n) => words.every((w) => keys[n.i].includes(w))) : [];
    matches.sort((a, b) => b.n_supervised - a.n_supervised || a.name.localeCompare(b.name, "fr"));
    // Supervisors first, then students
    const students = words.length ? onlyStudents.filter((s) => words.every((w) => s.key.includes(w))) : [];
    students.sort((a, b) => a.name.localeCompare(b.name, "fr") || a.year - b.year);
    const results = [
      ...matches.map((n) => ({ text: searchLabel(n), open: () => choose(n) })),
      ...students.map((s) => ({ text: `${s.name} (${s.year ? `thesis ${s.year}, ` : ""}student of ${nodes[s.from].name})`, open: () => chooseStudent(s) })),
    ];
    found.selectAll("*").remove();
    found.style("display", words.length ? null : "none");
    if (!results.length) found.append("div").text(waiting ? "Searching…" : "Nobody found among the supervisors and their students");
    found.selectAll("button").data(results.slice(0, 12)).join("button").text((d) => d.text).on("click", (_, d) => d.open());
    if (results.length > 12) found.append("div").text(`${results.length - 12} more: type more letters`);
    return results;
  }
  search.on("input focus", suggest).on("keydown", (event) => {
    if (event.key === "Escape") closeSearch();
    if (event.key === "Enter") { const [first] = suggest(); if (first) first.open(); }
  });
  finder.on("focusout", (event) => { if (!finder.node().contains(event.relatedTarget)) closeSearch(); });

  const sizeLabel = controls.append("label").text("Families with ");
  const minimum = sizeLabel.append("select").attr("aria-label", "Size of the families of the circle");
  minimum.selectAll("option").data([[100, "100 theses or more"], [50, "50 theses or more"], [30, "30 theses or more"], [10, "10 theses or more"]])
    .join("option").attr("value", (d) => d[0]).text((d) => d[1]);
  minimum.property("value", saved.minimum)
    .on("change", function () { saved.minimum = +this.value; show(null, null); });
  controls.append("button").attr("class", "ge-reset").text("Reset view (or double-click an empty area)").on("click", () => resetView());
  controls.append("a").attr("class", "ge-issue").attr("target", "_blank").attr("rel", "noopener")
    .attr("href", ISSUES)
    .text("Missing a name or see an error? Contact us.");

  // The area of a mark follows the number of theses supervised, between two areas in pixels
  const most = d3.max(nodes, (n) => n.n_supervised);
  const areaBetween = (low, high) => { const scale = d3.scaleLinear([1, most], [low, high]); return (n) => scale(n.n_supervised); };
  const area = areaBetween(32, 1150);
  const radiusOf = (size) => Math.sqrt(size / Math.PI);
  const symbol = (size) => d3.symbol(d3.symbolCircle, size)();
  const legend = root.append("div").attr("class", "ge-legend");
  const key = (text, draw) => {
    const item = legend.append("span");
    draw(item.append("svg").attr("width", 24).attr("height", 14).append("g").attr("transform", "translate(12,7)"));
    item.append("span").text(text);
  };
  Object.keys(GENDERS).forEach((g) =>
    key(GENDERS[g], (s) => s.append("path").attr("d", symbol(75)).attr("fill", COLOURS[g])));
  key("Year of own thesis unknown (approximate date)", (s) =>
    s.append("path").attr("d", symbol(65)).attr("fill", "#fff").attr("stroke", "#444").attr("stroke-width", 1.6));
  const sizes = legend.append("span");
  // drawn again in each view, with the areas of the view
  function drawSizes(areaOf) {
    sizes.selectAll("*").remove();
    sizes.append("span").text("Theses supervised:");
    [1, 20, 70].forEach((n) => {
      const size = areaOf({ n_supervised: n }), side = 2 * radiusOf(size) + 2;
      sizes.append("svg").attr("width", side).attr("height", side).append("path")
        .attr("transform", `translate(${side / 2},${side / 2})`).attr("d", symbol(size)).attr("fill", "#888");
      sizes.append("span").text(n);
    });
  }
  key("Other supervisor", (s) =>
    s.append("line").attr("x1", -12).attr("x2", 12).attr("stroke", "#777").attr("stroke-width", 1.5).attr("stroke-dasharray", "4 3"));

  const bar = root.append("div").attr("class", "ge-bar");
  const stage = root.append("div").attr("class", "ge-stage");
  const tip = root.append("div").attr("class", "ge-tip");

  // ---------------- drawing shared by the views ----------------
  let marks, paths, labels;
  function drawNodes(g, members, size, transform) {
    // the small marks over the large ones
    marks = g.append("g").selectAll("path").data(d3.sort(members, (n) => -n.n_supervised)).join("path").attr("class", "node")
      .attr("transform", transform)
      .attr("d", (n) => symbol(size(n)))
      .attr("fill", (n) => (n.dated ? COLOURS[n.gender] : "#fff"))
      .attr("stroke", (n) => (n.dated ? "#fff" : COLOURS[n.gender]))
      .attr("vector-effect", "non-scaling-stroke")
      .attr("stroke-width", (n) => (n.dated ? 0.7 : 1.5));
  }
  function highlight(node) {
    const on = node ? lineage(node) : null;
    marks.classed("dim", (n) => on && !on.has(n));
    if (labels) labels.classed("dim", (n) => on && !on.has(n));
    const lit = (l) => on && on.has(l.source) && on.has(l.target) &&
      (l.main || l.source === node || l.target === node);
    paths.classed("on", lit).classed("dim", (l) => on && !lit(l));
  }
  function tooltip(node, event) {
    tip.selectAll("*").remove();
    const line = (text, cls) => tip.append("div").attr("class", cls ?? null).text(text);
    tip.append("strong").style("font-size", "14px").text(node.name);
    line(GENDERS[node.gender] + (node.gender_source === "first name" ? " (guessed from the first name, INSEE data)" : ""));
    if (node.thesis_title) line(node.thesis_title, "title");
    line(node.thesis_title ? [node.thesis_university, node.thesis_year ?? "unknown year"].filter(Boolean).join(", ")
      : "Own thesis not in the database");
    const supervisors = [node.parent, ...node.others].filter(Boolean).map((n) => n.name);
    if (supervisors.length) line(`Supervised by ${supervisors.join(", ")}`);
    const years = node.first_supervised === node.last_supervised ? node.first_supervised
      : `${node.first_supervised}–${node.last_supervised}`;
    const students = node.children.length + node.othersOf.length;
    line(`${node.n_supervised} ${node.n_supervised > 1 ? "theses" : "thesis"} supervised (${years}), ` +
      `${students || "none"} of the students became ${students === 1 ? "a supervisor" : "supervisors"}`);
    placeTip(event);
  }
  function placeTip(event) {
    const at = event.type === "focus" ? event.target.getBoundingClientRect() : { x: event.clientX, y: event.clientY };
    const { offsetWidth: w, offsetHeight: h } = tip.node();
    const left = at.x + w + 20 > innerWidth ? at.x - w - 14 : at.x + 14;
    const top = at.y + h + 20 > innerHeight ? at.y - h - 10 : at.y + 14;
    tip.style("left", `${Math.max(4, left)}px`).style("top", `${Math.max(4, top)}px`).style("opacity", 1);
  }
  const enter = (event, node) => { highlight(node); tooltip(node, event); };
  const leave = () => { highlight(state.selected); tip.style("opacity", 0); };

  // On a touch screen, one finger scrolls the page until the figure is zoomed in with two fingers
  const twoFingers = function (event) {
    if (event.type === "touchstart") return event.touches.length > 1 || d3.zoomTransform(this).k > 1;
    return (!event.ctrlKey || event.type === "wheel") && !event.button;
  };
  const touchAction = (k) => (k > 1 ? "none" : "pan-x pan-y");

  // ---------------- all the families, around a circle ----------------
  function drawAll() {
    const shown = families.filter((f) => f.root.family_theses >= saved.minimum);
    const people = shown.flatMap((f) => f.members);
    bar.append("span").text(`${shown.length} of the ${families.length.toLocaleString("en")} families, ` +
      `${people.length.toLocaleString("en")} of the ${nodes.length.toLocaleString("en")} supervisors.`);
    bar.append("span").text("Each sector is a family of supervisors and their students; time runs from the centre outwards. " +
      "Click a person to see their students; scroll or pinch to zoom in and read the names.");

    const size = Math.min(width, height), R = size / 2 - (size < 600 ? 12 : 150); // margin for the names of the families
    const GAP = 4; // rows between two families
    const AXIS = 0.14; // angle left empty at the top, for the years
    const total = d3.sum(shown, (f) => f.rows + GAP);
    const turn = (row) => AXIS / 2 + (row / total) * (2 * Math.PI - AXIS);
    let start = 0;
    shown.forEach((f) => { f.start = start; start += f.rows + GAP; });
    const angle = (n) => turn(n.family.start + GAP / 2 + n.row + 0.5);
    // Few supervisors before 1950: these years are compressed, to leave room for the next ones
    const [first, last] = d3.extent(nodes, (n) => n.position);
    const radius = d3.scaleLinear().domain([first, 1950, last]).range([0.06 * R, 0.27 * R, R]);
    const at = (n) => d3.pointRadial(angle(n), radius(n.position));

    const svg = stage.append("svg").attr("width", width).attr("viewBox", [0, 0, width, size])
      .attr("role", "img").attr("aria-label", "Genealogical trees of the thesis supervisors, around a circle");
    const world = svg.append("g");
    const g = world.append("g");
    const centre = d3.zoomIdentity.translate(width / 2, size / 2);
    const mark = saved.minimum >= 50 ? areaBetween(14, 700) : areaBetween(9, 450);
    drawSizes(mark);
    const FONT = 12;
    const rowHeight = (R * 0.85 * (2 * Math.PI - AXIS)) / total; // between two neighbours, on the ring of the 2000s
    const zoom = d3.zoom().filter(twoFingers).scaleExtent([1, Math.max(16, (1.5 * FONT * 0.7) / rowHeight)])
      .translateExtent([[-width / 2, -size / 2], [width / 2, size / 2]]).on("zoom", ({ transform }) => {
      const { k } = transform;
      svg.style("touch-action", touchAction(k));
      g.attr("transform", transform);
      // the map grows, the marks and the text keep their size
      marks.attr("d", (n) => symbol(mark(n) / (k * k)));
      texts.attr("font-size", FONT / k);
      texts.selectAll(".label").style("stroke-width", `${3.5 / k}px`);
      // the names appear when there is room for them
      names.style("display", rowHeight * k >= FONT * 0.7 ? null : "none");
      familyNames.style("display", (f) => ((size >= 600 || k > 1.5) && (f.rows + GAP) * rowHeight * k >= FONT ? null : "none"));
      tip.style("opacity", 0);
    });

    // One family in two on a grey background
    g.append("g").selectAll("path").data(shown.filter((_, i) => i % 2 === 0)).join("path").attr("fill", "#f5f5f5")
      .attr("d", (f) => d3.arc()({ innerRadius: 0.06 * R, outerRadius: R + 6,
        startAngle: turn(f.start), endAngle: turn(f.start + f.rows + GAP) }));
    const years = [1920, ...d3.range(1950, 2021, 10)];
    g.append("g").selectAll("circle").data(years).join("circle").attr("r", radius).attr("fill", "none").attr("stroke", "#e0e0e0")
      .attr("vector-effect", "non-scaling-stroke");
    const inCircle = new Set(people);
    paths = g.append("g").attr("fill", "none").selectAll("path")
      .data(links.filter((l) => l.main && inCircle.has(l.source))).join("path")
      .attr("class", "link").attr("stroke", LINK).attr("vector-effect", "non-scaling-stroke").attr("stroke-width", 1)
      .attr("d", d3.linkRadial().angle(angle).radius((n) => radius(n.position)));
    drawNodes(g, people, mark, (n) => `translate(${at(n)})`);

    // Text along the radius, readable on both sides of the circle; sizes in em, as the font follows the zoom
    const texts = g.append("g");
    const radial = (a, r) => `rotate(${(a * 180) / Math.PI - 90}) translate(${r},0) rotate(${a > Math.PI ? 180 : 0})`;
    const write = (selection, a, gap) => selection.attr("class", "label").style("font-size", "inherit").attr("dy", "0.34em")
      .attr("text-anchor", (d) => (a(d) > Math.PI ? "end" : "start")).attr("dx", (d) => `${(a(d) > Math.PI ? -1 : 1) * gap(d)}em`);
    texts.append("g").selectAll("text").data(years).join("text").attr("class", "label year").style("font-size", "inherit")
      .attr("text-anchor", "middle").attr("y", (y) => -radius(y)).attr("dy", "0.34em").text((y) => y);
    const middle = (f) => turn(f.start + (f.rows + GAP) / 2);
    const familyNames = write(texts.append("g").selectAll("text").data(shown).join("text"), middle, () => 0.4)
      .attr("font-weight", "bold").attr("transform", (f) => radial(middle(f), R + 6)).text((f) => f.root.name);
    const names = texts.append("g");
    labels = write(names.selectAll("text").data(people).join("text"), angle, (n) => radiusOf(mark(n)) / FONT + 0.35)
      .attr("transform", (n) => radial(angle(n), radius(n.position))).text((n) => n.name);

    svg.call(zoom).call(zoom.transform, centre);
    resetCircle = () => svg.transition().duration(ZOOM_TIME / 2).call(zoom.transform, centre);
    svg.on("dblclick.zoom", (event) => { if (!nearest(event)) resetView(); });
    // The nearest person is the target: the marks are small
    const tree = d3.quadtree().x((n) => at(n)[0]).y((n) => at(n)[1]).addAll(people);
    const nearest = (event) => {
      const t = d3.zoomTransform(svg.node());
      return tree.find(...t.invert(d3.pointer(event.changedTouches?.[0] ?? event, svg.node())), 12 / t.k);
    };
    let current = null;
    svg.on("mousemove", (event) => {
      const node = nearest(event) ?? null;
      if (node) tooltip(node, event); else tip.style("opacity", 0);
      if (node !== current) { current = node; highlight(node); }
      svg.style("cursor", node ? "pointer" : "grab");
    }).on("mouseleave", () => { current = null; leave(); })
      .on("click", (event) => {
        const node = nearest(event);
        if (!node || event.defaultPrevented) return;
        tip.style("opacity", 0);
        svg.on("mousemove", null).on("mouseleave", null);
        highlight(node);
        travel(node, { svg, world, W: width, H: size, from: d3.zoomTransform(svg.node()).apply(at(node)), size: mark(node) });
      });
  }

  // ---------------- one family, from left to right ----------------
  function drawFamily(family) {
    const { members } = family;
    drawSizes(area);
    // Why the family is large: the founder's own supervisions, and the branches of their students
    const branch = (n) => 1 + d3.sum(n.children, branch);
    const founder = family.root;
    const students = founder.children.length + founder.othersOf.length;
    const branches = d3.sort(founder.children, (n) => -branch(n)).slice(0, 3).filter((n) => branch(n) > 1);
    bar.append("strong").text(`Family of ${founder.name}`);
    bar.append("span").text(`${founder.family_theses} theses supervised by ${members.filter((n) => n.parent || n === founder).length} people. ` +
      `${founder.name}: ${founder.n_supervised} ${founder.n_supervised > 1 ? "theses" : "thesis"} supervised, ` +
      `${students} ${students > 1 ? "students" : "student"} became ${students > 1 ? "supervisors" : "a supervisor"}.` +
      (branches.length ? ` Largest ${branches.length > 1 ? "branches" : "branch"}: ` +
        `${branches.map((n) => `${n.name} (${branch(n)} people)`).join(", ")}.` : ""));
    const inFamily = new Set(members);
    const W = Math.max(width, 720); // on a small screen, the tree scrolls sideways
    const ROW = 26, TOP = 34, LEFT = 24, RIGHT = 190;
    const height = TOP + family.rows * ROW + 14;
    const [first, last] = d3.extent(members, (n) => n.position);
    const x = d3.scaleLinear().domain([first, Math.max(last, first + 10)]).range([LEFT, W - RIGHT]);
    const y = (n) => TOP + (n.row + 0.5) * ROW;

    const svg = stage.append("svg").attr("width", W).attr("viewBox", [0, 0, W, height]).style("min-width", "720px")
      .attr("role", "group").attr("aria-label", `Genealogical tree of the students of ${family.root.name}`);
    const world = svg.append("g");
    const ticks = world.append("g").selectAll("g").data(x.ticks(Math.min(10, W / 90)).filter(Number.isInteger)).join("g")
      .attr("transform", (t) => `translate(${x(t)},0)`);
    ticks.append("line").attr("y1", 22).attr("y2", height).attr("stroke", "#eee");
    ticks.append("text").attr("class", "year").attr("text-anchor", "middle").attr("y", 15).text((t) => t);

    paths = world.append("g").attr("fill", "none").selectAll("path")
      .data(links.filter((l) => inFamily.has(l.source) && inFamily.has(l.target))).join("path")
      .attr("class", "link").attr("stroke", (l) => (l.main ? LINK : "#777")).attr("stroke-width", 1.3)
      .attr("stroke-dasharray", (l) => (l.main ? null : "4 3"))
      .attr("d", d3.linkHorizontal().x((n) => x(n.position)).y(y));
    // Beside the mark for those without students, above it for the others, whose links leave to the right
    labels = world.append("g").selectAll("text").data(members).join("text").attr("class", "label")
      .attr("x", (n) => x(n.position) + (n.children.length ? -4 : radiusOf(area(n)) + 6))
      .attr("y", (n) => y(n) + (n.children.length ? -radiusOf(area(n)) - 4 : 4))
      .attr("font-weight", (n) => (n === state.selected || n === family.root ? "bold" : null))
      .text((n) => n.name);
    drawNodes(world, members, area, (n) => `translate(${x(n.position)},${y(n)})`);
    marks.attr("tabindex", 0).attr("role", "img").attr("aria-label", (n) => `${n.name}, ${GENDERS[n.gender]}`);
    const select = (_, n) => {
      tip.style("opacity", 0);
      marks.on("mouseenter focus mouseleave blur", null);
      labels.on("mouseenter mouseleave", null);
      travel(n, { svg, world, W, H: height, from: [x(n.position), y(n)], size: area(n) });
    };
    marks.on("mouseenter focus", enter).on("mouseleave blur", leave).on("click", select)
      .on("keydown", (event, n) => { if (event.key === "Enter") select(event, n); });
    labels.style("cursor", "pointer").on("mouseenter", enter).on("mouseleave", leave).on("click", select);
    highlight(state.selected);
    if (root.node().isConnected) window.scrollTo(0, state.selected ? pageFor(svg.node(), y(state.selected)) : 0);
    svg.on("dblclick", (event) => { if (!event.target.closest(".node, .label")) resetView(); });
  }

  // ---------------- one supervisor and all their students ----------------
  async function readAllStudents() {
    if (!studentsOf) {
      const file = await loadStudents();
      const fields = Object.keys(file);
      studentsOf = d3.group(d3.range(file.from.length).map((i) =>
        Object.fromEntries(fields.map((f) => [f, file[f][i]]))), (s) => s.from);
      onlyStudents = [...studentsOf.values()].flat().filter((s) => s.node === null);
      onlyStudents.forEach((s) => { s.key = plain(s.name); });
    }
  }
  async function readStudents(person) {
    await readAllStudents();
    return studentsOf.get(person.i);
  }
  // Size of the view: with many students, a larger circle and smaller names
  function personLayout(n) {
    const LABEL = 190;
    const W = Math.max(width, 720);
    const R = Math.min(Math.max(130, (n * 15) / (2 * Math.PI)), W / 2 - LABEL);
    const font = Math.max(7, Math.min(12, (2 * Math.PI * R) / n - 0.5));
    // the same areas as in the family, smaller when the names are small
    const areaHere = (d) => area(d) * Math.min(1, (font / 11) ** 2);
    return { W, H: 2 * (R + LABEL), R, font, areaHere };
  }
  function drawCentre(g, person, size) {
    return g.append("path").attr("d", symbol(size)).attr("fill", person.dated ? COLOURS[person.gender] : "#fff")
      .attr("stroke", COLOURS[person.gender]).attr("stroke-width", 1.5);
  }
  function personHeader(person, students) {
    const n = students.length;
    const supervisors = students.filter((s) => s.node !== null).length;
    bar.selectAll("*").remove();
    allButton.classed("active", false);
    sizeLabel.style("display", "none");
    select.property("value", families.indexOf(person.family));
    drawSizes(personLayout(n).areaHere);
    bar.append("strong").text(`Students of ${person.name}`);
    bar.append("span").attr("class", "ge-thesis").text(person.thesis_title
      ? `Own thesis: ${[person.thesis_title, person.thesis_university, person.thesis_year ?? "unknown year"].filter(Boolean).join(", ")}.`
      : "Own thesis not in the database.");
    bar.append("span").text(`${n} ${n > 1 ? "students" : "student"}` +
      (supervisors ? `, of whom ${supervisors} became ${supervisors > 1 ? "supervisors" : "a supervisor"} (in bold)` : ""));
    if (!isAlone(person.family)) bar.append("button").text("Back to the family").on("click", () => show(person.family, person));
    [person.parent, ...person.others].filter(Boolean).forEach((s) =>
      bar.append("button").text(`Supervised by ${s.name}`).on("click", () => showPerson(s)));
  }

  // From any view to the students of a person: the mark clicked goes to the centre of the next view,
  // with the size it has there, while the rest of the view grows and fades. The last image of the
  // transition is the first one of the next view.
  // Position of the page which puts a height of the figure in the middle of the window
  const pageFor = (svg, y) => {
    const box = svg.getBoundingClientRect();
    return Math.max(0, scrollY + box.top + (y * box.width) / svg.viewBox.baseVal.width - innerHeight / 2);
  };
  let travelling = false;
  let trip = 0; // a click on a button during the transition cancels it
  async function travel(person, { svg, world, W, H, from, size }) {
    const current = ++trip;
    travelling = true;
    svg.style("pointer-events", "none").on(".zoom", null);
    const students = await readStudents(person);
    if (current !== trip) return;
    const next = personLayout(students.length);
    // The header above the figure may change height: the mark starts where it was on the screen
    const before = svg.node().getBoundingClientRect();
    personHeader(person, students);
    const shift = (svg.node().getBoundingClientRect().top - before.top) * (W / before.width);
    const start = [from[0], from[1] - shift], to = [W / 2, next.H / 2];
    const mark = drawCentre(svg, person, size).attr("transform", `translate(${start})`);
    const place = d3.interpolateArray(start, to), grow = d3.interpolateNumber(size, next.areaHere(person));
    const tall = d3.interpolateNumber(H, next.H), K = 4;
    // The page scrolls with the mark, which ends in the middle of the window
    const s = stage.node();
    const down = d3.interpolateNumber(scrollY, pageFor(svg.node(), next.H / 2));
    const side = d3.interpolateNumber(s.scrollLeft, (s.scrollWidth - s.clientWidth) / 2);
    svg.transition().duration(ZOOM_TIME).ease(d3.easeCubicInOut)
      .tween("travel", () => (t) => {
        const [x, y] = place(t);
        const k = K ** t;
        svg.attr("viewBox", [0, 0, W, tall(t)]);
        window.scrollTo(0, down(t));
        s.scrollLeft = side(t);
        world.attr("transform", `translate(${x},${y}) scale(${k}) translate(${-from[0]},${-from[1]})`)
          .attr("opacity", Math.max(0, 1 - 1.25 * t));
        mark.attr("transform", `translate(${x},${y})`).attr("d", symbol(grow(t)));
      })
      .on("end", () => { if (current === trip) showPerson(person); });
  }

  // student: found by the search, highlighted among the others
  async function showPerson(person, student = null) {
    const current = ++trip;
    const students = await readStudents(person);
    if (current !== trip) return;
    clear({ family: person.family, selected: person, person, student });
    personHeader(person, students);
    if (student) bar.append("span").attr("class", "ge-thesis").text(`${student.name}: ${student.theses.replaceAll("\n", "; ")}`);
    drawPerson(person, students, student);
    const svg = stage.select("svg").node();
    window.scrollTo(0, pageFor(svg, svg.viewBox.baseVal.height / 2));
    // on a small screen, the stage scrolls sideways: start from the middle
    const s = stage.node();
    s.scrollLeft = (s.scrollWidth - s.clientWidth) / 2;
    requestAnimationFrame(() => { s.scrollLeft = (s.scrollWidth - s.clientWidth) / 2; });
  }
  function drawPerson(person, students, student = null) {
    // Students around the circle, clockwise from the top in the order of their theses
    const n = students.length;
    const { W, H, R, font, areaHere } = personLayout(n);
    const angle = (i) => ((i + 0.5) / n) * 2 * Math.PI;
    const svg = stage.append("svg").attr("width", W).attr("viewBox", [0, 0, W, H]).style("min-width", "720px")
      .attr("role", "group").attr("aria-label", `The students of ${person.name}`);
    const world = svg.append("g");
    const g = world.append("g");
    // Zooming out stops when the whole figure is in the window
    const box = svg.node().getBoundingClientRect();
    const whole = Math.min(1, (0.97 * innerHeight) / box.height, stage.node().clientWidth / box.width);
    const zoom = d3.zoom().filter(twoFingers).scaleExtent([whole, 6]).translateExtent([[0, 0], [W, H]])
      .on("zoom", ({ transform }) => { svg.style("touch-action", touchAction(transform.k)); g.attr("transform", transform); tip.style("opacity", 0); });
    svg.style("touch-action", touchAction(1)).call(zoom).on("dblclick.zoom", (event) => { if (!event.target.closest(".student")) resetView(); });
    const centre = g.append("g").attr("transform", `translate(${W / 2},${H / 2})`);

    const size = (s) => areaHere(s.node === null ? { n_supervised: 1 } : nodes[s.node]);
    const at = (i, r) => d3.pointRadial(angle(i), r);
    const move = (selection) => selection.transition().duration(GROW_TIME).delay((_, i) => (i / n) * GROW_TIME);
    const rays = centre.append("g").selectAll("line").data(students).join("line")
      .attr("stroke", (s) => (s.node === null ? "#d0d0d0" : "#888"));
    move(rays).attr("x2", (_, i) => at(i, R)[0]).attr("y2", (_, i) => at(i, R)[1]);

    const items = centre.append("g").selectAll("g").data(students).join("g")
      .style("cursor", (s) => (s.node === null ? "default" : "pointer"))
      .attr("class", "student").attr("tabindex", 0).attr("role", "img")
      .attr("aria-label", (s) => `${s.name}, ${GENDERS[s.gender]}, ${s.year ?? "unknown year"}`);
    const symbols = items.append("path").attr("d", (s) => symbol(size(s))).attr("fill", (s) => COLOURS[s.gender]);
    move(symbols).attr("transform", (_, i) => `translate(${at(i, R)})`);
    const names = items.append("text").attr("class", "label").style("font-size", `${font}px`)
      .attr("font-weight", (s) => (s.node === null ? null : "bold")).attr("dy", "0.34em").attr("opacity", 0)
      .attr("text-anchor", (_, i) => (angle(i) > Math.PI ? "end" : "start"))
      .attr("transform", (s, i) => {
        const a = (angle(i) * 180) / Math.PI;
        return `rotate(${a - 90}) translate(${R + radiusOf(size(s)) + 5},0) rotate(${a > 180 ? 180 : 0})`;
      })
      .text((s) => {
        const name = s.name.length > 26 ? `${s.name.slice(0, 25)}…` : s.name;
        return s.year ? `${name}, ${s.year}` : name;
      });
    names.transition().delay((_, i) => GROW_TIME + (i / n) * GROW_TIME).duration(200).attr("opacity", 1);

    const only = (one) => {
      items.classed("dim", (s) => one && s !== one);
      rays.classed("dim", (s) => one && s !== one);
    };
    if (student) {
      centre.classed("searched", true); // the highlight stays: the other names must remain readable
      only(student);
      names.filter((s) => s === student).style("font-size", `${Math.max(font, 13)}px`).attr("font-weight", "bold");
    }
    const over = (event, student) => {
      only(student);
      tip.selectAll("*").remove();
      tip.append("strong").style("font-size", "14px").text(student.name);
      tip.append("div").text(GENDERS[student.gender] + (student.gender_source === "first name" ? " (guessed from the first name, INSEE data)" : ""));
      tip.append("div").attr("class", "title").text(student.theses);
      if (student.node !== null) tip.append("div").text("Became a supervisor: click to see their students");
      placeTip(event);
    };
    const out = () => { only(student); tip.style("opacity", 0); };
    const open = (_, s) => {
      if (s.node === null) return;
      out();
      items.on("mouseenter focus mouseleave blur", null);
      const [x, y] = at(students.indexOf(s), R);
      travel(nodes[s.node], { svg, world, W, H, from: d3.zoomTransform(svg.node()).apply([W / 2 + x, H / 2 + y]), size: size(s) });
    };
    items.on("mouseenter focus", over).on("mouseleave blur", out).on("click", open)
      .on("keydown", (event, s) => { if (event.key === "Enter") open(event, s); });

    drawCentre(centre, person, areaHere(person));
    centre.append("text").attr("class", "label").attr("text-anchor", "middle").attr("y", radiusOf(areaHere(person)) + 18)
      .style("font-size", "15px").attr("font-weight", "bold").text(person.name)
      .attr("opacity", 0).transition().duration(GROW_TIME).attr("opacity", 1);
  }

  function clear(next) {
    travelling = false;
    Object.assign(state, next);
    saved.family = next.family?.root.i ?? null;
    saved.selected = next.selected?.i ?? null;
    saved.person = next.person?.i ?? null;
    saved.student = next.student ?? null;
    // the address follows the view, to be shared: #person= or #family= and an identifier (IdRef)
    const shown = next.person ? `#person=${next.person.entity_id}` : next.family ? `#family=${next.family.root.entity_id}` : "";
    if (shown !== location.hash) {
      history[reading ? "replaceState" : "pushState"](null, "", location.pathname + location.search + shown);
    }
    stage.selectAll("*").remove();
    bar.selectAll("*").remove();
    tip.style("opacity", 0);
  }
  // The button, or a double click on an empty area. Circle: the whole circle again; one family: nobody
  // selected; the students of a person: back to their family, or to the circle if they are alone in it
  let resetCircle;
  function resetView() {
    getSelection()?.removeAllRanges();
    search.property("value", ""); closeSearch();
    if (state.family && !isAlone(state.family)) show(state.family, null);
    else if (state.family || travelling) show(null, null);
    else resetCircle();
  }
  function show(family, selected) {
    if (family && isAlone(family)) { showPerson(family.root); return; }
    trip++;
    clear({ family, selected, person: null });
    allButton.classed("active", !family);
    sizeLabel.style("display", family ? "none" : null);
    select.property("value", family ? families.indexOf(family) : "");
    if (family) drawFamily(family); else drawAll();
  }
  function readAddress() {
    const address = new URLSearchParams(location.hash.slice(1));
    const find = (key) => nodes.find((n) => n.entity_id === address.get(key));
    saved.person = find("person")?.i ?? null;
    saved.family = find("family")?.i ?? null;
    saved.selected = null;
    saved.student = null;
  }
  function showSaved() {
    reading = true;
    if (saved.person !== null) showPerson(nodes[saved.person], saved.student);
    else show(nodes[saved.family]?.family ?? null, nodes[saved.selected] ?? null);
    reading = false;
  }
  if (!opened) readAddress();
  opened = true;
  showSaved();
  goBack = () => { readAddress(); showSaved(); };
  return root.node();
}
