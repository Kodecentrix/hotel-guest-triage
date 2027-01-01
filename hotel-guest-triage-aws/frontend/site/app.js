// Guest assistance frontend for the hotel triage API.
//
// It uses only the three endpoints the API already has, through the same origin
// (nginx forwards them to the api service), so the backend needs no change:
//   GET  /health                 is the assistant reachable?
//   POST /messages               send a request, returns 202 { request_id, status }
//   GET  /messages/{request_id}  { status: queued | answered | escalated, route, reply }
//
// Everything the guest typed is shown with textContent, never innerHTML.

(() => {
  "use strict";

  const MAX_MESSAGE = 1000;
  const HISTORY_KEY = "kodecentrix.requests";
  const HISTORY_LIMIT = 10;
  const PREVIEW_LENGTH = 80;
  const POLL_FAST_MS = 2000;     // first 30 seconds
  const POLL_SLOW_MS = 5000;     // after that
  const POLL_FAST_FOR_MS = 30000;
  const POLL_GIVE_UP_MS = 120000;
  const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

  const $ = (id) => document.getElementById(id);

  const form = $("request-form");
  const nameInput = $("guest_name");
  const roomInput = $("room");
  const messageInput = $("message");
  const counter = $("counter");
  const messageError = $("message-error");
  const formError = $("form-error");
  const sendButton = $("send-button");

  const tracker = $("tracker");
  const tagCode = $("tag-code");
  const tagMeta = $("tag-meta");
  const copyButton = $("copy-code");
  const steps = $("steps");
  const doneName = $("done-name");
  const doneNote = $("done-note");
  const reply = $("reply");
  const replyFrom = $("reply-from");
  const replyText = $("reply-text");
  const waiting = $("waiting");
  const checkAgain = $("check-again");
  const newRequest = $("new-request");

  const historyList = $("history-list");
  const historyEmpty = $("history-empty");
  const clearHistory = $("clear-history");

  let activeId = null;
  let pollTimer = null;

  // ---------------------------------------------------------------- helpers

  const codeFor = (id) => id.slice(0, 8).toUpperCase();

  function timeLabel(ms) {
    const date = new Date(ms);
    const sameDay = date.toDateString() === new Date().toDateString();
    const time = date.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
    return sameDay ? `Today, ${time}` : `${date.toLocaleDateString([], { day: "numeric", month: "short" })}, ${time}`;
  }

  async function api(path, options = {}) {
    let response;
    try {
      response = await fetch(path, {
        cache: "no-store",
        headers: { Accept: "application/json", ...(options.body ? { "Content-Type": "application/json" } : {}) },
        ...options,
      });
    } catch {
      throw new Error("We couldn't reach the hotel system. Check your connection and try again.");
    }

    let data = null;
    try { data = await response.json(); } catch { /* nginx error pages are not JSON */ }

    if (response.ok) return data;

    const error = new Error(messageForStatus(response.status, data));
    error.status = response.status;
    throw error;
  }

  function messageForStatus(status, data) {
    if (status === 400 && data && typeof data.detail === "string") return `Please check your request: ${data.detail}.`;
    if (status === 404) return "We can't find this request. Requests are kept for 7 days.";
    if (status === 413) return "Your message is too long. Please keep it under 1,000 characters.";
    if (status === 422) return "Please check your name, room and message, then send again.";
    if (status === 429) return "You've sent several requests in a short time. Please wait a minute, or dial 9 for the front desk.";
    if (status >= 500) return "The hotel system is busy right now. Please try again in a moment, or dial 9 for the front desk.";
    return "Something went wrong sending your request. Please try again.";
  }

  // ---------------------------------------------------------------- history (this device only)

  function loadHistory() {
    try {
      const items = JSON.parse(localStorage.getItem(HISTORY_KEY) || "[]");
      return Array.isArray(items) ? items.filter((item) => item && UUID.test(item.id)) : [];
    } catch {
      return [];
    }
  }

  function saveHistory(items) {
    try { localStorage.setItem(HISTORY_KEY, JSON.stringify(items.slice(0, HISTORY_LIMIT))); } catch { /* private mode: history just won't persist */ }
  }

  function upsertHistory(entry) {
    const items = loadHistory().filter((item) => item.id !== entry.id);
    const previous = loadHistory().find((item) => item.id === entry.id) || {};
    items.unshift({ ...previous, ...entry });
    saveHistory(items);
    renderHistory();
  }

  function renderHistory() {
    const items = loadHistory();
    historyList.replaceChildren();
    historyEmpty.hidden = items.length > 0;
    clearHistory.hidden = items.length === 0;

    for (const item of items) {
      const li = document.createElement("li");
      const button = document.createElement("button");
      button.type = "button";
      button.className = "history-item";
      button.setAttribute("aria-label", `Open request ${codeFor(item.id)}`);

      const preview = document.createElement("span");
      preview.className = "history-preview";
      preview.textContent = item.preview || `Request ${codeFor(item.id)}`;

      const pill = document.createElement("span");
      pill.className = "pill";
      pill.dataset.status = item.status || "queued";
      pill.textContent = statusLabel(item.status);

      const when = document.createElement("span");
      when.className = "history-when";
      when.textContent = `${codeFor(item.id)}, ${timeLabel(item.createdAt || Date.now())}`;

      button.append(preview, pill, when);
      button.addEventListener("click", () => openRequest(item.id));
      li.append(button);
      historyList.append(li);
    }
  }

  function statusLabel(status) {
    if (status === "answered") return "Answered";
    if (status === "escalated") return "With front desk";
    return "In progress";
  }

  // ---------------------------------------------------------------- service status

  async function checkService() {
    const el = $("service-state");
    const text = $("service-state-text");
    try {
      await api("/health");
      el.dataset.state = "up";
      text.textContent = "Guest assistant is online";
    } catch {
      el.dataset.state = "down";
      text.textContent = "Assistant unreachable. Dial 9 for the front desk";
    }
  }

  // ---------------------------------------------------------------- form

  function updateCounter() {
    const length = messageInput.value.length;
    counter.textContent = `${length} / ${MAX_MESSAGE}`;
    counter.classList.toggle("near-limit", length > MAX_MESSAGE * 0.9);
    if (length > 0) showFieldError("");
  }

  function showFieldError(text) {
    messageError.textContent = text;
    messageError.hidden = !text;
    messageInput.setAttribute("aria-invalid", text ? "true" : "false");
  }

  function showFormError(text) {
    formError.textContent = text;
    formError.hidden = !text;
  }

  document.querySelectorAll(".topic").forEach((button) => {
    button.addEventListener("click", () => {
      messageInput.value = button.dataset.text;
      updateCounter();
      messageInput.focus();
      messageInput.setSelectionRange(messageInput.value.length, messageInput.value.length);
    });
  });

  messageInput.addEventListener("input", updateCounter);

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    showFormError("");

    const message = messageInput.value.trim();
    if (!message) {
      showFieldError("Please write your message before sending.");
      messageInput.focus();
      return;
    }

    const body = {
      guest_name: nameInput.value.trim().slice(0, 80) || "Guest",
      room: roomInput.value.trim().slice(0, 10),
      message: message.slice(0, MAX_MESSAGE),
    };

    sendButton.disabled = true;
    sendButton.textContent = "Sending…";

    try {
      const data = await api("/messages", { method: "POST", body: JSON.stringify(body) });
      if (!data || !UUID.test(data.request_id)) throw new Error("The hotel system sent an unexpected reply. Please try again.");

      upsertHistory({
        id: data.request_id,
        preview: message.length > PREVIEW_LENGTH ? `${message.slice(0, PREVIEW_LENGTH - 1)}…` : message,
        room: body.room,
        createdAt: Date.now(),
        status: data.status || "queued",
      });

      messageInput.value = "";
      updateCounter();
      openRequest(data.request_id, { fresh: true });
    } catch (error) {
      showFormError(error.message);
    } finally {
      sendButton.disabled = false;
      sendButton.textContent = "Send request";
    }
  });

  // ---------------------------------------------------------------- tracker

  function setStep(stepName, state) {
    const li = steps.querySelector(`[data-step="${stepName}"]`);
    if (state) li.dataset.state = state; else delete li.dataset.state;
  }

  function showStatus(data) {
    waiting.hidden = true;

    if (data.status === "answered" || data.status === "escalated") {
      const toDesk = data.status === "escalated";
      setStep("sent", "done");
      setStep("working", "done");
      setStep("done", "done");
      doneName.textContent = toDesk ? "Passed to the front desk" : "Answered";
      doneNote.textContent = toDesk ? "A team member will follow up" : "Your answer is below";

      reply.hidden = false;
      reply.dataset.route = toDesk ? "staff" : "faq";
      replyFrom.textContent = toDesk ? "From the front desk" : "From our guest assistant";
      replyText.textContent = data.reply || (toDesk
        ? "Your request has been passed to our front desk team, and someone will get back to you shortly."
        : "Your request has been answered.");
      return true;
    }

    setStep("sent", "done");
    setStep("working", "active");
    setStep("done", null);
    doneName.textContent = "Reply";
    doneNote.textContent = "You'll see it here";
    reply.hidden = true;
    return false;
  }

  function stopPolling() {
    if (pollTimer) clearTimeout(pollTimer);
    pollTimer = null;
  }

  function openRequest(id, { fresh = false } = {}) {
    stopPolling();
    activeId = id;

    const entry = loadHistory().find((item) => item.id === id) || {};
    tagCode.textContent = codeFor(id);
    tagMeta.textContent = [entry.room ? `Room ${entry.room}` : null, timeLabel(entry.createdAt || Date.now())]
      .filter(Boolean).join(", ");

    setStep("sent", "done");
    setStep("working", "active");
    setStep("done", null);
    reply.hidden = true;
    waiting.hidden = true;
    tracker.hidden = false;

    if (fresh || window.matchMedia("(max-width: 60rem)").matches) {
      tracker.scrollIntoView({ behavior: matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth", block: "start" });
    }
    $("tracker-title").setAttribute("tabindex", "-1");
    $("tracker-title").focus({ preventScroll: true });

    poll(id, Date.now());
  }

  async function poll(id, startedAt) {
    if (id !== activeId) return;

    try {
      const data = await api(`/messages/${encodeURIComponent(id)}`);
      if (id !== activeId) return;

      upsertHistory({ id, status: data.status });
      if (showStatus(data)) return;
    } catch (error) {
      if (id !== activeId) return;
      if (error.status === 404) {
        setStep("working", null);
        waiting.hidden = false;
        $("waiting-text").textContent = error.message;
        checkAgain.hidden = true;
        return;
      }
      // Network blips and 5xx: keep trying until the give-up time.
    }

    const elapsed = Date.now() - startedAt;
    if (elapsed >= POLL_GIVE_UP_MS) {
      waiting.hidden = false;
      checkAgain.hidden = false;
      $("waiting-text").textContent =
        "This is taking longer than usual. Your request is safe, and you can check again or dial 9 for the front desk.";
      return;
    }

    pollTimer = setTimeout(() => poll(id, startedAt), elapsed < POLL_FAST_FOR_MS ? POLL_FAST_MS : POLL_SLOW_MS);
  }

  checkAgain.addEventListener("click", () => {
    if (!activeId) return;
    waiting.hidden = true;
    setStep("working", "active");
    poll(activeId, Date.now());
  });

  newRequest.addEventListener("click", () => {
    stopPolling();
    activeId = null;
    tracker.hidden = true;
    messageInput.focus();
  });

  copyButton.addEventListener("click", async () => {
    if (!activeId) return;
    const code = codeFor(activeId);
    try {
      await navigator.clipboard.writeText(code);
      copyButton.textContent = "Copied";
    } catch {
      copyButton.textContent = code;
    }
    setTimeout(() => { copyButton.textContent = "Copy"; }, 2000);
  });

  clearHistory.addEventListener("click", () => {
    saveHistory([]);
    renderHistory();
  });

  // ---------------------------------------------------------------- start

  updateCounter();
  renderHistory();
  checkService();
})();
