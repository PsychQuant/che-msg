(function (request) {
  "use strict";
  // Reads one screen of an open Instagram conversation (PsychQuant/che-msg#129). The command line tool
  // appends "(<request as JSON>)" and runs it with safari-browser js --file. Keep the file one expression:
  // safari-browser may run code that is not one a second time.
  //
  // It changes nothing but the scroll position of the message area. Requests:
  //   {action: "state",  thread}            where the message area is scrolled to
  //   {action: "scroll", thread, position}  the same, after setting scrollTop to position
  //   {action: "read",   thread}            the same, with the elements that are rendered now
  // The reply is a JSON string: {error: <code>}, or the fields of state() and, for read, items.
  //
  // Elements are found by structure, never by class name or by a known message. What cannot be found is
  // an error, not an empty result.

  var CENTRED = 60;
  var MESSAGE_IMAGE_WIDTH = 90;

  function reply(value) { return JSON.stringify(value); }
  function round(number) { return Math.round(number * 10) / 10; }
  function list(root, selector) { return Array.prototype.slice.call(root.querySelectorAll(selector)); }

  var path = /^\/direct\/t\/(\d+)\/?$/.exec(location.pathname);
  if (!/(^|\.)instagram\.com$/.test(location.hostname) || !path || path[1] !== request.thread) {
    return reply({ error: "other-page" });
  }

  // The message area is the scrolling column-reverse box that holds text. The list of conversations on the
  // left also scrolls, but it is not column-reverse.
  var areas = list(document, "div").filter(function (element) {
    var style = getComputedStyle(element);
    return /^(auto|scroll)$/.test(style.overflowY) && style.flexDirection === "column-reverse"
      && element.clientHeight > 0 && element.querySelector('[dir="auto"]') !== null;
  });
  var scrolling = areas.filter(function (element) { return element.scrollHeight > element.clientHeight; });
  if (scrolling.length > 0) { areas = scrolling; }
  if (areas.length !== 1) { return reply({ error: areas.length === 0 ? "no-message-area" : "several-message-areas" }); }
  var area = areas[0];
  var box = area.getBoundingClientRect();

  function profileOf(link) {
    var match = /^(?:https:\/\/(?:www\.)?instagram\.com)?\/([A-Za-z0-9._]{1,30})\/?$/.exec(link.getAttribute("href") || "");
    return match ? match[1] : null;
  }

  function margins(rect) { return { dl: rect.left - box.left, dr: box.right - rect.right }; }
  function centred(rect) { var m = margins(rect); return Math.abs(m.dl - m.dr) < CENTRED; }
  // The position in the conversation: it stays the same while the area scrolls.
  function contentY(rect) { return round(rect.top - box.top + area.scrollTop); }

  // The other person is the one profile the title bar links to: above the message area, within its width.
  var partners = [];
  list(document, "a[href]").forEach(function (link) {
    var name = profileOf(link);
    var rect = link.getBoundingClientRect();
    var middle = (rect.left + rect.right) / 2;
    if (name === null || area.contains(link) || rect.right <= rect.left || rect.bottom > box.top + 1
        || middle < box.left || middle > box.right) { return; }
    if (partners.indexOf(name) < 0) { partners.push(name); }
  });
  if (partners.length !== 1) { return reply({ error: partners.length === 0 ? "no-partner" : "several-partners" }); }

  function visibleText(element) {
    // innerText leaves out emoji that are images; their alt text is the emoji.
    if (element.querySelector("img[alt]") === null) {
      return String(element.innerText === undefined ? element.textContent : element.innerText).trim();
    }
    var parts = [];
    (function walk(node) {
      Array.prototype.forEach.call(node.childNodes, function (child) {
        if (child.nodeType === 3) { parts.push(child.data); return; }
        if (child.nodeType !== 1) { return; }
        var tag = child.tagName.toUpperCase();
        if (tag === "IMG") { parts.push(child.getAttribute("alt") || ""); }
        else if (tag === "BR") { parts.push("\n"); }
        else { walk(child); }
      });
    })(element);
    return parts.join("").trim();
  }

  // The card with the other person's profile is only at the start of a conversation. Its link to the
  // profile has text and is centred; the profile links next to messages are pictures at the left edge.
  function profileCard() {
    var found = null;
    list(area, "a[href]").forEach(function (link) {
      var rect = link.getBoundingClientRect();
      if (profileOf(link) !== partners[0] || visibleText(link) === "" || !centred(rect)) { return; }
      var y = contentY(rect);
      if (found === null || y < found) { found = y; }
    });
    return found;
  }

  function state() {
    return {
      partner: partners[0],
      scrollTop: round(area.scrollTop),
      scrollHeight: area.scrollHeight,
      clientHeight: area.clientHeight,
      profileCard: profileCard()
    };
  }

  function hasOwnText(element) {
    return Array.prototype.some.call(element.childNodes, function (node) {
      return node.nodeType === 3 && node.data.trim() !== "";
    });
  }

  // The innermost dir="auto" elements, but not below one that has text of its own, which would be lost.
  function textElements() {
    var all = list(area, '[dir="auto"]');
    var owners = all.filter(hasOwnText);
    return all.filter(function (element) {
      if (owners.some(function (owner) { return owner !== element && owner.contains(element); })) { return false; }
      return hasOwnText(element) || element.querySelector('[dir="auto"]') === null;
    });
  }

  function item(kind, element, text, href) {
    var rect = element.getBoundingClientRect();
    if (rect.right <= rect.left || rect.bottom <= rect.top) { return null; }
    var m = margins(rect);
    var button = element.closest('button,[role="button"]');
    return {
      kind: kind, text: text, href: href, y: contentY(rect), height: round(rect.bottom - rect.top),
      dl: round(m.dl), dr: round(m.dr),
      button: button !== null && text !== "" && visibleText(button) === text
    };
  }

  function items() {
    var texts = textElements().map(function (element) {
      var text = visibleText(element);
      return text === "" ? null : item("text", element, text, null);
    });
    var images = list(area, "img").filter(function (image) {
      var rect = image.getBoundingClientRect();
      return rect.right - rect.left >= MESSAGE_IMAGE_WIDTH;
    }).map(function (image) { return item("image", image, (image.getAttribute("alt") || "").trim(), null); });
    var links = list(area, "a[href]").map(function (link) {
      return item("link", link, "", profileOf(link) === partners[0] ? "/" + partners[0] + "/" : link.href);
    });
    return texts.concat(images, links).filter(function (entry) { return entry !== null; });
  }

  if (request.action === "scroll") { area.scrollTop = request.position; }
  var result = state();
  if (request.action === "read") { result.items = items(); }
  return reply(result);
})
