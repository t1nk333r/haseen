// haseen console (plan 275): the page's only script. It runs the passkey
// ceremonies, sends every write as JSON with the session's CSRF token, asks
// for the passkey again when a write needs it, and shows times in the
// reader's own zone. No library, no inline code (the policy allows neither).
//
// The CSRF token is never in a page. A sign-in or a passkey check answers
// with it, and it is kept in this origin's localStorage, which, unlike the
// cookie, another port of localhost cannot read (plan 275, part 2 review).
// Without it a write asks for the passkey, which brings it back.
"use strict";

(() => {
  const CSRF_KEY = "haseen-console-csrf";
  const storage = (() => {
    try {
      return window.localStorage;
    } catch {
      return null;
    }
  })();
  const csrf = () => storage?.getItem(CSRF_KEY) ?? "";
  const keepCsrf = (data) => {
    if (data && typeof data.csrf === "string") storage?.setItem(CSRF_KEY, data.csrf);
    return data;
  };

  // --- base64url ---------------------------------------------------------
  const toB64 = (buf) => {
    const bytes = new Uint8Array(buf);
    let s = "";
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  };
  const fromB64 = (text) => {
    const s = atob(text.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((text.length + 3) % 4));
    return Uint8Array.from(s, (c) => c.charCodeAt(0));
  };

  // --- talking to the console ---------------------------------------------
  class ApiError extends Error {
    constructor(message, body) {
      super(message);
      this.body = body;
    }
  }

  async function post(path, body = {}) {
    const res = await fetch(path, {
      method: "POST",
      credentials: "same-origin",
      headers: { "content-type": "application/json", "x-csrf-token": csrf() },
      body: JSON.stringify(body),
    });
    let data = {};
    try {
      data = await res.json();
    } catch {
      data = { error: `The console answered ${res.status}.` };
    }
    if (!res.ok) throw new ApiError(data.error || `The console answered ${res.status}.`, data);
    return keepCsrf(data);
  }

  // A write that needs a fresh passkey answers {stepup: true}: check the
  // passkey, then try the write once more.
  async function write(path, body) {
    try {
      return await post(path, body);
    } catch (e) {
      if (!(e instanceof ApiError) || !e.body?.stepup) throw e;
      await passkeyGet("/api/stepup/begin", "/api/stepup/finish");
      return post(path, body);
    }
  }

  // --- the ceremonies -------------------------------------------------------
  const creationOptions = (o) => ({
    ...o,
    challenge: fromB64(o.challenge),
    user: { ...o.user, id: fromB64(o.user.id) },
    excludeCredentials: (o.excludeCredentials || []).map((c) => ({ ...c, id: fromB64(c.id) })),
  });
  const requestOptions = (o) => ({
    ...o,
    challenge: fromB64(o.challenge),
    allowCredentials: (o.allowCredentials || []).map((c) => ({ ...c, id: fromB64(c.id) })),
  });

  async function passkeyCreate(begin, finish, body) {
    const { ceremony, publicKey } = await post(begin, body);
    const cred = await navigator.credentials.create({ publicKey: creationOptions(publicKey) });
    if (!cred) throw new Error("No passkey was made.");
    const r = cred.response;
    // The begin's own fields come again: an enrollment's code and name are
    // kept by nobody in between.
    return post(finish, {
      ...body,
      ceremony,
      credential: {
        id: cred.id,
        clientDataJSON: toB64(r.clientDataJSON),
        attestationObject: toB64(r.attestationObject),
      },
    });
  }

  async function passkeyGet(begin, finish) {
    const { ceremony, publicKey } = await post(begin);
    const cred = await navigator.credentials.get({ publicKey: requestOptions(publicKey) });
    if (!cred) throw new Error("No passkey was used.");
    const r = cred.response;
    return post(finish, {
      ceremony,
      credential: {
        id: cred.id,
        clientDataJSON: toB64(r.clientDataJSON),
        authenticatorData: toB64(r.authenticatorData),
        signature: toB64(r.signature),
      },
    });
  }

  // The browser's own errors, in words: a closed dialog is not a failure.
  function explain(e) {
    if (e instanceof ApiError) return e.message;
    switch (e?.name) {
      case "NotAllowedError":
        return "The passkey dialog was closed or timed out. Try again when ready.";
      case "InvalidStateError":
        return "This device already has a passkey for this console.";
      case "SecurityError":
        return "The browser refused passkeys at this address. Open the console at its own address.";
      case "NotSupportedError":
        return "This browser or device cannot make this kind of passkey.";
      default:
        return e?.message || "Something went wrong.";
    }
  }

  // --- feedback ---------------------------------------------------------------
  const toastEl = document.querySelector("[data-toast]");
  let toastTimer;
  function toast(text, tone = "ok") {
    if (!toastEl) return;
    toastEl.textContent = text;
    toastEl.dataset.tone = tone;
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => (toastEl.hidden = true), 4000);
  }

  function showError(scope, text) {
    const el = scope?.querySelector("[data-error]") ?? document.querySelector("[data-error]");
    if (el) {
      el.textContent = text;
      el.hidden = !text;
    } else if (text) {
      toast(text, "no");
    }
  }

  // Disables the button while the work runs, so nothing is sent twice.
  async function busy(button, work) {
    if (button) {
      button.disabled = true;
      button.setAttribute("aria-busy", "true");
    }
    try {
      return await work();
    } finally {
      if (button) {
        button.disabled = false;
        button.removeAttribute("aria-busy");
      }
    }
  }

  // --- the actions -------------------------------------------------------------
  const actions = {
    async login(btn) {
      showError(document, "");
      try {
        await busy(btn, () => passkeyGet("/api/login/begin", "/api/login/finish"));
        location.reload();
      } catch (e) {
        showError(document, explain(e));
      }
    },
    async logout(btn) {
      await busy(btn, () => post("/api/logout")).catch(() => {});
      storage?.removeItem(CSRF_KEY);
      location.assign("/");
    },
    async "logout-all"(btn) {
      if (!confirm("Sign out every session, this one included?")) return;
      try {
        await busy(btn, () => write("/api/logout-all"));
        storage?.removeItem(CSRF_KEY);
        location.assign("/");
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    "show-add"() {
      const form = document.querySelector('[data-form="add-passkey"]');
      if (!form) return;
      form.hidden = false;
      form.querySelector("input")?.select();
    },
    "hide-add"() {
      const form = document.querySelector('[data-form="add-passkey"]');
      if (form) form.hidden = true;
    },
    async "change-confirm"(btn) {
      try {
        await busy(btn, () => write("/api/change/confirm", { id: btn.dataset.id }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "change-revert"(btn) {
      try {
        await busy(btn, () => write("/api/change/revert", { id: btn.dataset.id }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "remove-passkey"(btn) {
      const label = btn.dataset.label || "this passkey";
      if (!confirm(`Remove “${label}”? It will no longer sign in.`)) return;
      try {
        await busy(btn, () => write("/api/passkeys/remove", { id: btn.dataset.id }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
  };

  const forms = {
    async ssh(form) {
      const el = form.elements;
      const settings = {
        running: el.running.checked,
        at_boot: el.at_boot.checked,
        passwords: el.passwords.checked,
        port: Number(el.port.value),
        root_login: el.root_login.value,
      };
      // The port sshd is on now stays allowed; a new one must be below 1024.
      const current = Number(el.port.dataset.current);
      if (!Number.isInteger(settings.port) || settings.port < 1 || (settings.port > 1023 && settings.port !== current)) {
        return showError(form, "A new port is a number from 1 to 1023: below 1024 only root may listen.");
      }
      if (!settings.running && !confirm("Turn SSH off? Nobody logs in over SSH until it is on again.")) return;
      showError(form, "");
      try {
        const r = await busy(form.querySelector("button[type=submit]"), () => write("/api/ssh/set", settings));
        if (r.changed === false) toast("Nothing to change.");
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async enroll(form) {
      const code = form.elements.code.value.trim();
      const label = form.elements.label.value.trim();
      if (!code) return showError(form, "Enter the code from sudo haseen console claim.");
      if (!label) return showError(form, "Give the passkey a name.");
      showError(form, "");
      try {
        await busy(form.querySelector("button[type=submit]"), () =>
          passkeyCreate("/api/enroll/begin", "/api/enroll/finish", { code, label }),
        );
        location.assign("/");
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async "add-passkey"(form) {
      const label = form.elements.label.value.trim();
      if (!label) return showError(form, "Give the passkey a name.");
      showError(form, "");
      try {
        await busy(form.querySelector("button[type=submit]"), async () => {
          try {
            return await passkeyCreate("/api/passkeys/begin", "/api/passkeys/finish", { label });
          } catch (e) {
            if (!(e instanceof ApiError) || !e.body?.stepup) throw e;
            await passkeyGet("/api/stepup/begin", "/api/stepup/finish");
            return passkeyCreate("/api/passkeys/begin", "/api/passkeys/finish", { label });
          }
        });
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
  };

  document.addEventListener("click", (ev) => {
    const copy = ev.target.closest("[data-copy]");
    if (copy) {
      navigator.clipboard?.writeText(copy.dataset.copy).then(
        () => toast("Copied."),
        () => toast("Copy it by hand: the browser refused.", "no"),
      );
      return;
    }
    const el = ev.target.closest("[data-action]");
    if (!el || el.disabled) return;
    const run = actions[el.dataset.action];
    if (run) {
      ev.preventDefault();
      run(el);
    }
  });

  document.addEventListener("submit", (ev) => {
    const form = ev.target.closest("[data-form]");
    const run = form && forms[form.dataset.form];
    if (run) {
      ev.preventDefault();
      run(form);
    }
  });

  // Codes are easier to read in groups of four.
  document.addEventListener("input", (ev) => {
    const input = ev.target;
    if (input.name !== "code") return;
    const raw = input.value.toUpperCase().replace(/[^0-9A-Z]/g, "").slice(0, 12);
    const grouped = raw.match(/.{1,4}/g)?.join("-") ?? "";
    if (grouped !== input.value) input.value = grouped;
  });

  // --- times in the reader's zone -------------------------------------------------
  const rtf = new Intl.RelativeTimeFormat(undefined, { numeric: "auto" });
  const full = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" });
  function relative(date) {
    const secs = (date.getTime() - Date.now()) / 1000;
    const abs = Math.abs(secs);
    if (abs < 45) return "just now";
    if (abs < 3600) return rtf.format(Math.round(secs / 60), "minute");
    if (abs < 86400) return rtf.format(Math.round(secs / 3600), "hour");
    if (abs < 7 * 86400) return rtf.format(Math.round(secs / 86400), "day");
    return full.format(date);
  }
  function paintTimes() {
    for (const t of document.querySelectorAll("time[data-rel]")) {
      const d = new Date(t.dateTime);
      if (Number.isNaN(d.getTime())) continue;
      t.textContent = relative(d);
      t.title = full.format(d);
    }
  }
  paintTimes();
  setInterval(paintTimes, 30000);

  // A change waiting for its confirmation counts down; at zero it is being
  // undone, and the page reloads once to show how things are now. A page
  // that opens at zero says so and does not reload again: the undo may
  // still be running, or may have failed (plan 276 review, finding 3).
  for (const el of document.querySelectorAll("[data-countdown]")) {
    const start = Number(el.dataset.countdown);
    if (start <= 0) {
      el.textContent = "now";
      continue;
    }
    const end = Date.now() + start * 1000;
    const tick = () => {
      const left = Math.max(0, Math.round((end - Date.now()) / 1000));
      el.textContent = `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`;
      if (left === 0) {
        clearInterval(timer);
        setTimeout(() => location.reload(), 3000);
      }
    };
    const timer = setInterval(tick, 1000);
    tick();
  }

  if (!window.PublicKeyCredential) {
    for (const el of document.querySelectorAll('[data-action="login"], [data-form] button[type=submit]')) {
      el.disabled = true;
    }
    showError(document, "This browser cannot use passkeys. Open the console in a current browser.");
  }
})();
