// inst/www/modal.js -- Shiny's dialogs without Bootstrap (task 17 part D). Shiny opens and closes a dialog with Bootstrap's
// jQuery plugin `modal`; the workbench loads no Bootstrap, so a dialog stood at the end of the page, behind the navigation
// bar, its Cancel button did nothing and closing it failed. This is the part of that plugin Shiny uses; workbench.css has the looks.
$(function () {
  if ($.fn.modal) return;
  $.fn.modal = function (action) {
    return this.each(function () {
      var m = $(this);
      if (action === 'hide') { if (m.hasClass('in')) { m.removeClass('in').trigger('hidden.bs.modal'); } }   // Shiny removes it from the page
      else if (!m.hasClass('in')) { m.addClass('in').trigger('shown.bs.modal'); }
    });
  };
  $(document).on('click', '#shiny-modal [data-dismiss=modal], #shiny-modal [data-bs-dismiss=modal]', function () { $('#shiny-modal').modal('hide'); });
  $(document).on('mousedown', '#shiny-modal', function (e) { if (e.target === this && $(this).attr('data-backdrop') !== 'static') $(this).modal('hide'); });
  $(document).on('keyup', function (e) { var m = $('#shiny-modal'); if (e.key === 'Escape' && m.length && m.attr('data-keyboard') !== 'false') m.modal('hide'); });
});
