/* design.js -- the Design tab's builder (task 13 part D4): insert a grammar token at the cursor of the design text field,
   with the same spacing rule as design_builder_insert() in R/design.R (no space at the start of the text, after a newline
   or after a space; otherwise one space), put the cursor after the token, and tell Shiny the text changed. */
function wbDesignAdd(id, token) {
  var ta = document.getElementById(id); if (!ta) return;
  var v = ta.value, pos = (typeof ta.selectionStart === 'number') ? ta.selectionStart : v.length;
  var before = v.slice(0, pos), after = v.slice(pos);
  var sep = (before === '' || /[\n ]$/.test(before)) ? '' : ' ';
  ta.value = before + sep + token + after;
  var c = before.length + sep.length + token.length; ta.focus(); ta.setSelectionRange(c, c);
  if (window.jQuery) window.jQuery(ta).trigger('input'); else ta.dispatchEvent(new Event('input', {bubbles: true}));
}
