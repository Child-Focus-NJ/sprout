// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails

// Dashboard charts: Chartkick helpers in the views draw with Chart.js.
import "chartkick"
import "Chart.bundle"
import "sms_templates"
import "email_templates"

// Textareas marked data-autogrow stretch to fit what's typed instead of scrolling inside a fixed box.
function autogrow(textarea) {
  textarea.style.height = "auto";
  const borders = textarea.offsetHeight - textarea.clientHeight;
  textarea.style.height = `${textarea.scrollHeight + borders}px`;
}

document.addEventListener("input", (event) => {
  if (event.target.matches("textarea[data-autogrow]")) autogrow(event.target);
});

document.querySelectorAll("textarea[data-autogrow]").forEach(autogrow);

// Close note action menus when focus or a click moves outside them.
function closeOutsideNoteActions(event) {
  document.querySelectorAll(".note-actions[open]").forEach((menu) => {
    if (!menu.contains(event.target)) menu.open = false;
  });
}

document.addEventListener("click", closeOutsideNoteActions);
document.addEventListener("focusin", closeOutsideNoteActions);

document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape") return;

  const menu = event.target.closest(".note-actions[open]");
  if (!menu) return;

  menu.open = false;
  menu.querySelector("summary").focus();
  event.preventDefault();
});

// Keep note deletion confirmation visible regardless of timeline scroll position.
function openNoteDeleteConfirmation() {
  const dialog = document.getElementById("note-delete-confirmation");
  if (!dialog || typeof dialog.showModal !== "function") return;

  dialog.close();
  dialog.showModal();

  dialog.addEventListener("cancel", (event) => {
    event.preventDefault();
    dialog.querySelector("a").click();
  });
}

openNoteDeleteConfirmation();
