// An email template fills in an editable draft of the subject and message
const pendingLoads = new WeakMap();
// The template last filled in and the text it gave, so a draft is only treated as staff's own once they edit it
const filledDrafts = new WeakMap();
// The template the draft goes with, so the menu can go back to it; starts as the one the page selected
const chosenTemplates = new WeakMap();

function chosenTemplate(picker) {
  if (chosenTemplates.has(picker)) return chosenTemplates.get(picker);
  return [ ...picker.options ].find((option) => option.defaultSelected)?.value || "";
}

function draftFields(form) {
  return [ form.querySelector("[data-email-subject]"), form.querySelector("[data-email-message]") ];
}

function draftText(form) {
  return draftFields(form).map((field) => field.value).join("\n");
}

function loading(form, active) {
  form.setAttribute("aria-busy", String(active));
  const send = form.querySelector("button[type='submit']");
  send.disabled = active || "sendDisabled" in send.dataset;
}

function cancelLoad(form) {
  pendingLoads.get(form)?.abort();
  pendingLoads.delete(form);
  loading(form, false);
}

function clearPicker(form, statusText) {
  const picker = form.querySelector("[data-email-template-picker]");
  picker.value = "";
  chosenTemplates.set(picker, "");
  form.querySelector("[data-email-template-status]").textContent = statusText;
  filledDrafts.delete(form);
}

document.addEventListener("email-recipient-changed", (event) => {
  const form = event.target;
  cancelLoad(form);
  clearPicker(form, "");
});

document.addEventListener("input", (event) => {
  if (!event.target.matches("[data-email-subject], [data-email-message]")) return;
  const form = event.target.form;
  if (!pendingLoads.has(form)) return;
  cancelLoad(form);
  clearPicker(form, "Template loading canceled. Your draft was kept.");
});

document.addEventListener("change", async (event) => {
  const picker = event.target.closest("[data-email-template-picker]");
  if (!picker) return;
  const form = picker.form;
  const status = form.querySelector("[data-email-template-status]");
  cancelLoad(form);
  status.textContent = "";
  if (!picker.value) { // Switching to a custom email keeps the current draft.
    filledDrafts.delete(form);
    chosenTemplates.set(picker, "");
    return;
  }

  // Ask before a template replaces something staff wrote themselves
  const filled = filledDrafts.get(form);
  const ownDraft = draftFields(form).some((field) => field.value.trim()) && draftText(form) !== filled?.text;
  if (ownDraft && !window.confirm("Replace your draft with this template?")) {
    picker.value = chosenTemplate(picker);
    return;
  }

  const controller = new AbortController();
  pendingLoads.set(form, controller);
  loading(form, true);
  status.textContent = "Loading template…";
  try {
    const url = new URL(form.dataset.emailTemplateUrl, window.location.origin);
    url.searchParams.set("template_id", picker.value);
    const response = await fetch(url, { headers: { Accept: "application/json" }, signal: controller.signal });
    if (!response.ok || response.redirected) throw new Error("Template unavailable");
    const result = await response.json();
    if (typeof result.subject !== "string" || typeof result.body !== "string") throw new Error("Invalid template");
    if (pendingLoads.get(form) !== controller) return;
    pendingLoads.delete(form);
    const [ subject, message ] = draftFields(form);
    subject.value = result.subject;
    message.value = result.body;
    [ subject, message ].forEach((field) => field.dispatchEvent(new Event("input", { bubbles: true })));
    filledDrafts.set(form, { text: draftText(form) });
    chosenTemplates.set(picker, picker.value);
    status.textContent = "Template loaded. Review and edit the email before sending.";
  } catch (error) {
    if (error.name === "AbortError" || pendingLoads.get(form) !== controller) return;
    picker.value = chosenTemplate(picker);
    status.textContent = "Could not load this template. Your draft was kept. Try again or write a custom email.";
  } finally {
    if (pendingLoads.get(form) === controller) pendingLoads.delete(form);
    if (!pendingLoads.has(form)) loading(form, false);
  }
});
