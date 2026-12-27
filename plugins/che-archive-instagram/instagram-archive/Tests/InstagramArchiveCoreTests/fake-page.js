// A made-up Instagram conversation page for the tests (PsychQuant/che-msg#129): just enough DOM for
// scripts/instagram-page.js. The message area is column-reverse (scrollTop is 0 at the bottom and negative
// above it), renders only what is near the visible part, and loads older messages when it reaches the top.
// It is built from what the issue describes, not from a saved page.
var fake = (function () {
  var AREA = { left: 400, top: 100, width: 800, height: 800 };
  var CARD_HEIGHT = 300;
  var config = {
    path: "/direct/t/100200300/", host: "www.instagram.com", partner: "example_partner",
    messages: [], loaded: 0, loadStep: 0, card: true, rendered: null, hole: null, shift: 0, frozen: false,
    direction: "column-reverse", areas: 1, titleLinks: ["/example_partner/"], buttons: true
  };
  var scrollTop = 0;

  function Text(data) { this.nodeType = 3; this.data = data; }
  function Element(tag, attributes, rect, children) {
    this.nodeType = 1; this.tagName = tag.toUpperCase(); this.attributes = attributes || {};
    this.rect = rect; this.childNodes = children || []; this.style = {}; this.parent = null;
    var self = this;
    this.childNodes.forEach(function (child) { child.parent = self; });
  }
  Element.prototype.getAttribute = function (name) {
    return Object.prototype.hasOwnProperty.call(this.attributes, name) ? this.attributes[name] : null;
  };
  Element.prototype.getBoundingClientRect = function () { return this.rect; };
  Element.prototype.descendants = function () {
    var all = [];
    this.childNodes.forEach(function (child) {
      if (child.nodeType === 1) { all.push(child); all = all.concat(child.descendants()); }
    });
    return all;
  };
  Element.prototype.matches = function (selector) {
    var self = this;
    return selector.split(",").some(function (part) {
      var match = /^([a-z]*)(?:\[([a-z]+)(?:="([^"]*)")?\])?$/.exec(part.trim());
      if (!match) { throw new Error("the fake DOM does not know the selector " + part); }
      if (match[1] && match[1].toUpperCase() !== self.tagName) { return false; }
      if (match[2] === undefined) { return true; }
      var value = self.getAttribute(match[2]);
      return value !== null && (match[3] === undefined || value === match[3]);
    });
  };
  Element.prototype.querySelectorAll = function (selector) {
    return this.descendants().filter(function (element) { return element.matches(selector); });
  };
  Element.prototype.querySelector = function (selector) { return this.querySelectorAll(selector)[0] || null; };
  Element.prototype.contains = function (other) {
    for (var node = other; node; node = node.parent) { if (node === this) { return true; } }
    return false;
  };
  Element.prototype.closest = function (selector) {
    for (var node = this; node; node = node.parent) { if (node.matches(selector)) { return node; } }
    return null;
  };
  Object.defineProperty(Element.prototype, "innerText", { get: function () {
    return this.childNodes.map(function (child) {
      if (child.nodeType === 3) { return child.data; }
      return child.tagName === "BR" ? "\n" : child.innerText;
    }).join("");
  } });
  Object.defineProperty(Element.prototype, "href", { get: function () {
    var value = this.getAttribute("href");
    return value !== null && value.charAt(0) === "/" ? "https://www.instagram.com" + value : value;
  } });

  function rect(left, top, width, height) {
    return { left: left, top: top, right: left + width, bottom: top + height };
  }
  function label(text, box) { return new Element("div", { dir: "auto" }, box, [new Text(text)]); }

  function heightOf(message) { return message.height || 60; }
  function loadedMessages() { return config.messages.slice(config.messages.length - config.loaded); }
  function allLoaded() { return config.loaded >= config.messages.length; }
  function scrollHeight() {
    var sum = loadedMessages().reduce(function (total, message) { return total + heightOf(message); }, 0);
    return Math.max(AREA.height, sum + (allLoaded() && config.card ? CARD_HEIGHT : 0));
  }

  // The parts of one message; top is its position on the screen.
  function build(message, top) {
    var height = heightOf(message) - 10;
    var width = message.width || Math.min(400, Math.max(30, (message.text || "").length * 14));
    var left = message.side === "time" ? AREA.left + (AREA.width - width) / 2
      : message.side === "me" ? AREA.left + AREA.width - 20 - width : AREA.left + 60;
    var box = rect(left, top, width, height);
    if (message.nodes) { return message.nodes(Element, Text, box, rect); }
    var nodes = [];
    if (message.kind === "image") {
      nodes.push(new Element("img", { alt: message.text || "" }, rect(left, top, message.width || 200, height)));
    } else if (message.kind === "link") {
      nodes.push(new Element("a", { href: message.href }, box, [label(message.text, box)]));
    } else {
      nodes.push(new Element("div", { role: "button" }, box, [label(message.text, box)]));
    }
    if (message.side === "them") {
      nodes.push(new Element("a", { href: "/" + config.partner + "/" }, rect(AREA.left + 10, top, 28, 28),
        [new Element("img", { alt: "avatar" }, rect(AREA.left + 10, top, 28, 28))]));
    }
    if (config.buttons && message.side !== "time") {
      ["傳達心情", "回覆", "查看更多選項"].forEach(function (text, index) {
        var button = rect(message.side === "me" ? left - 100 + index * 30 : left + width + 10 + index * 30, top, 20, 20);
        nodes.push(new Element("div", { role: "button" }, button, [label(text, button)]));
      });
    }
    return nodes;
  }

  function card(top) {
    var middle = AREA.left + AREA.width / 2;
    var link = rect(middle - 60, top + 200, 120, 30);
    return [
      new Element("img", { alt: "profile picture" }, rect(middle - 50, top + 20, 100, 100)),
      label("Example Partner", rect(middle - 80, top + 130, 160, 30)),
      new Element("a", { href: "/" + config.partner + "/" }, link, [label("查看個人檔案", link)])
    ];
  }

  function renderedNodes() {
    var nodes = [];
    // The bottom of the newest message is at the bottom of the box when scrollTop is 0.
    var bottom = AREA.top + AREA.height - scrollTop + config.shift;
    var messages = loadedMessages();
    for (var i = messages.length - 1; i >= 0; i -= 1) {
      var top = bottom - heightOf(messages[i]);
      var near = bottom > AREA.top - 100 && top < AREA.top + AREA.height + 100;
      var y = top - AREA.top;
      var hidden = config.hole !== null && y >= config.hole[0] && y < config.hole[1];
      if (near && !hidden && (config.rendered === null || (y >= config.rendered[0] && y < config.rendered[1]))) {
        nodes = build(messages[i], top).concat(nodes);
      }
      bottom = top;
    }
    if (allLoaded() && config.card && bottom > AREA.top - 100) { nodes = card(bottom - CARD_HEIGHT).concat(nodes); }
    return nodes;
  }

  function messageArea() {
    var area = new Element("div", {}, rect(AREA.left, AREA.top, AREA.width, AREA.height), renderedNodes());
    area.style = { overflowY: "scroll", flexDirection: config.direction };
    area.clientHeight = AREA.height;
    Object.defineProperty(area, "scrollHeight", { get: scrollHeight });
    Object.defineProperty(area, "scrollTop", {
      get: function () { return scrollTop; },
      set: function (value) {
        if (config.frozen) { return; }
        var top = -(scrollHeight() - AREA.height);
        scrollTop = Math.min(0, Math.max(top, value));
        if (scrollTop === top && !allLoaded()) {
          config.loaded = Math.min(config.messages.length, config.loaded + config.loadStep);
        }
        area.childNodes = renderedNodes();
        area.childNodes.forEach(function (child) { child.parent = area; });
      }
    });
    return area;
  }

  function page() {
    var row = rect(0, 100, 380, 70);
    var conversations = new Element("div", {}, rect(0, 100, 400, 800), [label("Another conversation", row)]);
    conversations.style = { overflowY: "scroll", flexDirection: "column" };
    conversations.clientHeight = 800; conversations.scrollHeight = 3000; conversations.scrollTop = 0;
    var own = new Element("a", { href: "/example_me/" }, rect(10, 20, 40, 40), []);
    var title = config.titleLinks.map(function (href, index) {
      return new Element("a", { href: href }, rect(420 + index * 200, 30, 150, 50), [new Text("Example Partner")]);
    });
    var areas = [];
    for (var i = 0; i < config.areas; i += 1) { areas.push(messageArea()); }
    return new Element("body", {}, rect(0, 0, 1200, 900), [own, conversations].concat(title, areas));
  }

  return {
    set: function (changes) {
      Object.keys(changes).forEach(function (key) { config[key] = changes[key]; });
      if (!config.loadStep) { config.loaded = config.messages.length; }
      location = { hostname: config.host, pathname: config.path };
      document = page();
    },
    // A second page call sees the page as it is then.
    refresh: function () { document = page(); }
  };
})();
var document, location;
function getComputedStyle(element) { return element.style; }
