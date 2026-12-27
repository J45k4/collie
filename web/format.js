// Treat all message content as text. No raw HTML, embedded resources or
// navigation to local files. Links require a user gesture in the reader.
export function el(tag, className = "", text = "") {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

export function icon(name) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns, "svg");
  const use = document.createElementNS(ns, "use");
  use.setAttribute("href", "#i-" + name);
  svg.setAttribute("aria-hidden", "true");
  svg.append(use);
  return svg;
}

function inline(node, text) {
  const pattern = /`([^`\n]+)`|\*\*([^*\n]+)\*\*|\[([^\]\n]{1,512})\]\((https?:\/\/[^\s)]+)\)|(https?:\/\/[^\s<]+)/gi;
  let from = 0;
  for (const match of text.matchAll(pattern)) {
    const [raw, code, bold, label, url, bare] = match;
    node.append(text.slice(from, match.index));
    from = match.index + raw.length;
    if (code) node.append(el("code", "", code));
    else if (bold) node.append(el("strong", "", bold));
    else {
      const target = url || bare.replace(/[.,!?)\]]+$/, "");
      const link = el("a", "", label || target);
      link.href = target;
      if (!["https:", "http:"].includes(link.protocol) || !link.hostname) {
        node.append(raw);
        continue;
      }
      link.rel = "noopener noreferrer";
      link.target = "_blank";
      node.append(link);
      if (bare) node.append(bare.slice(target.length));
    }
  }
  node.append(text.slice(from));
  return node;
}

function cells(line) {
  return line.trim().replace(/^\||\|$/g, "").split("|").map(cell => cell.trim());
}

export function links(node, text) {
  const pattern = /https?:\/\/[^\s<]+/gi;
  let from = 0;
  for (const match of text.matchAll(pattern)) {
    const bare = match[0];
    node.append(text.slice(from, match.index));
    from = match.index + bare.length;
    const target = bare.replace(/[.,!?)\]]+$/, "");
    const link = el("a", "", target);
    link.href = target;
    if (!["https:", "http:"].includes(link.protocol) || !link.hostname) {
      node.append(bare);
      continue;
    }
    link.rel = "noopener noreferrer";
    link.target = "_blank";
    node.append(link);
    node.append(bare.slice(target.length));
  }
  node.append(text.slice(from));
  return node;
}

export function prose(text) {
  const body = el("div", "prose");
  const lines = text.split(/\r?\n/);
  let paragraph = [];
  function flush() {
    if (paragraph.length) body.append(inline(el("p"), paragraph.join("\n")));
    paragraph = [];
  }
  const listItem = /^\s*(?:[-*+]|\d+\.)\s+(.+)/;
  for (let i = 0; i < lines.length;) {
    const line = lines[i++];
    if (!line.trim()) { flush(); continue; }
    if (line.startsWith("```")) {
      flush();
      const start = i;
      while (i < lines.length && !lines[i].startsWith("```")) i++;
      body.append(el("pre", "", lines.slice(start, i).join("\n")));
      i++;
    } else if (line.includes("|") && lines[i]?.includes("|") &&
               cells(lines[i]).every(cell => /^:?-{2,}:?$/.test(cell))) {
      flush();
      const wrap = el("div", "table");
      const table = el("table");
      function row(columns, tag) {
        const tr = el("tr");
        for (const value of cells(columns)) tr.append(inline(el(tag), value));
        table.append(tr);
      }
      row(line, "th");
      i++;
      while (i < lines.length && lines[i].includes("|")) row(lines[i++], "td");
      wrap.append(table);
      body.append(wrap);
    } else if (/^#{1,6}\s/.test(line)) {
      flush();
      body.append(inline(el("h3"), line.replace(/^#+\s+/, "")));
    } else if (listItem.test(line)) {
      flush();
      const list = el(/^\s*\d/.test(line) ? "ol" : "ul");
      let item = line;
      while (true) {
        list.append(inline(el("li"), item.match(listItem)[1]));
        if (i >= lines.length || !listItem.test(lines[i])) break;
        item = lines[i++];
      }
      body.append(list);
    } else paragraph.push(line);
  }
  flush();
  return body;
}
