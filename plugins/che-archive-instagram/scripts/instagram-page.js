(function (request) {
  "use strict";
  // Reads one screen of an open Instagram conversation (PsychQuant/che-msg#129). The command line tool
  // appends "(<request as JSON>)" and runs it with safari-browser js --file. Keep the file one expression:
  // safari-browser may run code that is not one a second time.
  //
  // It changes nothing but the scroll position of the message area. Requests:
  //   {action: "partner", thread}                    the account the title bar links to
  //   {action: "state",   thread, partner}           where the message area is scrolled to
  //   {action: "scroll",  thread, partner, position} the same, after setting scrollTop to position
  //   {action: "read",    thread, partner}           the same, with the elements that are rendered now
  // The reply is a JSON string: {error: <code>}, or the fields asked for. All but the first carry the account
  // that the user confirmed, and nothing is read or scrolled when the title bar links to another one.
  //
  // Elements are found by structure, never by class name or by a known message. What cannot be found is
  // an error, not an empty result.

  var CENTRED = 60;
  var MESSAGE_IMAGE_WIDTH = 90;
  var VIEW_PROFILE = "查看個人檔案";

  function reply(value) { return JSON.stringify(value); }
  function round(number) { return Math.round(number * 10) / 10; }
  function list(root, selector) { return Array.prototype.slice.call(root.querySelectorAll(selector)); }

  var path = /^\/direct\/t\/([0-9]+)\/?$/.exec(location.pathname);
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
    if (area.contains(link)) { return; }
    var name = profileOf(link);
    var rect = link.getBoundingClientRect();
    var middle = (rect.left + rect.right) / 2;
    if (name === null || rect.right <= rect.left || rect.bottom > box.top + 1
        || middle < box.left || middle > box.right) { return; }
    if (partners.indexOf(name) < 0) { partners.push(name); }
  });
  if (partners.length !== 1) { return reply({ error: partners.length === 0 ? "no-partner" : "several-partners" }); }

  if (request.action === "partner") { return reply({ partner: partners[0] }); }
  if (request.partner !== partners[0]) { return reply({ error: "wrong-partner", partner: partners[0] }); }

  function width(element) {
    var rect = element.getBoundingClientRect();
    return rect.right - rect.left;
  }
  // Emoji are small images whose alt text is the emoji. A larger image is a picture.
  function emoji(element) { return width(element) < MESSAGE_IMAGE_WIDTH ? element.getAttribute("alt") || "" : ""; }

  // What a person sees of the text in an element: without what is hidden, with a new line for each block, and
  // with emoji, which innerText leaves out. "outside" leaves out nested dir="auto" elements.
  function visibleText(element, outside) {
    var text = "";
    var newLine = false;
    function add(piece) {
      if (piece === "") { return; }
      if (newLine && text !== "" && !/\n$/.test(text)) { text += "\n"; }
      newLine = false;
      text += piece;
    }
    (function walk(node) {
      var style = getComputedStyle(node);
      var seen = style.visibility === "visible";
      Array.prototype.forEach.call(node.childNodes, function (child) {
        if (child.nodeType === 3) {
          if (!seen) { return; }
          if (/^(pre|break)/.test(style.whiteSpace)) { add(child.data); return; }
          var piece = child.data.replace(/[ \t\r\n]+/g, " ");
          add(newLine || /(^|[ \n])$/.test(text) ? piece.replace(/^ /, "") : piece);
          return;
        }
        if (child.nodeType !== 1 || (outside && child.getAttribute("dir") === "auto")) { return; }
        var tag = child.tagName.toUpperCase();
        var display = getComputedStyle(child).display;
        if (display === "none") { return; }
        if (tag === "BR") { newLine = false; text += "\n"; return; }
        if (tag === "IMG") { if (getComputedStyle(child).visibility === "visible") { add(emoji(child)); } return; }
        var block = !/^(inline|contents)/.test(display);
        if (block) { newLine = true; }
        walk(child);
        if (block) { newLine = true; }
      });
    })(element);
    return text.trim();
  }

  // The innermost dir="auto" elements, but not below one that has text of its own, which would be lost.
  function textElements(root) {
    var all = list(root, '[dir="auto"]');
    var owners = all.filter(function (element) { return visibleText(element, true) !== ""; });
    return all.filter(function (element) {
      if (owners.some(function (owner) { return owner !== element && owner.contains(element); })) { return false; }
      return owners.indexOf(element) >= 0 || element.querySelector('[dir="auto"]') === null;
    });
  }

  function leadsToPartner(link) { return profileOf(link) === partners[0]; }

  // The card with the other person's profile, which is only at the start of a conversation: the smallest
  // element around the "view profile" control that also holds a link to the profile and something else, a
  // name or a picture, and in which every link, text and larger picture is centred. A link alone is not the
  // card, wherever it is.
  function findCard() {
    var controls = list(area, 'a[href],button,[role="button"]').filter(function (element) {
      return visibleText(element) === VIEW_PROFILE;
    });
    for (var i = 0; i < controls.length; i += 1) {
      for (var block = controls[i].parentNode; block && block !== area; block = block.parentNode) {
        var parts = list(block, "a[href],img").concat(textElements(block));
        var others = parts.filter(function (part) { return !part.contains(controls[i]) && !controls[i].contains(part); });
        if (others.length === 0 || !list(block, "a[href]").some(leadsToPartner)) { continue; }
        var apart = parts.some(function (part) {
          return !centred(part.getBoundingClientRect()) && (part.tagName !== "IMG" || width(part) >= MESSAGE_IMAGE_WIDTH);
        });
        if (!apart) { return block; }
        break;
      }
    }
    return null;
  }

  if (request.action === "scroll") { area.scrollTop = request.position; }
  var card = findCard();

  function state() {
    return {
      scrollTop: round(area.scrollTop),
      scrollHeight: area.scrollHeight,
      clientHeight: area.clientHeight,
      profileCard: card === null ? null : contentY(card.getBoundingClientRect())
    };
  }

  // The picture next to a message: a link to the profile that holds small images and no text.
  function isAvatar(link) {
    var images = list(link, "img");
    return leadsToPartner(link) && images.length > 0 && String(link.innerText).trim() === ""
      && images.every(function (image) { return width(image) < MESSAGE_IMAGE_WIDTH; });
  }

  function roleOf(kind, element, text) {
    if (card !== null && card.contains(element)) { return "card"; }
    if (kind === "link") { return isAvatar(element) ? "avatar" : null; }
    var button = element.closest('button,[role="button"]');
    return button !== null && text !== "" && visibleText(button) === text ? "button" : null;
  }

  function item(kind, element, text, href) {
    var rect = element.getBoundingClientRect();
    if (rect.right <= rect.left || rect.bottom <= rect.top) { return null; }
    var m = margins(rect);
    return {
      kind: kind, text: text, href: href, y: contentY(rect), height: round(rect.bottom - rect.top),
      width: round(rect.right - rect.left), dl: round(m.dl), dr: round(m.dr), role: roleOf(kind, element, text)
    };
  }

  function items() {
    var texts = textElements(area).map(function (element) {
      var text = visibleText(element);
      return text === "" ? null : item("text", element, text, null);
    });
    var images = list(area, "img").filter(function (image) {
      return width(image) >= MESSAGE_IMAGE_WIDTH;
    }).map(function (image) { return item("image", image, (image.getAttribute("alt") || "").trim(), null); });
    var links = list(area, "a[href]").map(function (link) {
      return item("link", link, "", link.href);
    });
    return texts.concat(images, links).filter(function (entry) { return entry !== null; });
  }

  var result = state();
  if (request.action === "read") { result.items = items(); }
  return reply(result);
})
