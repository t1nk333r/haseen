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
    // --- Sharing (plan 277) ---------------------------------------------------
    "samba-edit"(btn) {
      const form = document.querySelector('[data-form="samba-share"]');
      if (!form) return;
      let share;
      try {
        share = JSON.parse(btn.dataset.share);
      } catch {
        return;
      }
      const el = form.elements;
      el.name.value = share.name;
      el.name.readOnly = true;
      el.comment.value = share.comment || "";
      el.path.value = share.path;
      el.read_only.checked = !!share.read_only;
      el.guest.checked = !!share.guest;
      el.valid_users.value = (share.valid_users || []).join(" ");
      el.force_group.value = share.force_group || "";
      el.create_mask.value = share.create_mask || "";
      sambaFormMode(form, `Change ${share.name}`, "Save the share", true);
      form.closest(".card")?.scrollIntoView({ behavior: "smooth", block: "start" });
      el.comment.focus();
    },
    "samba-new"() {
      const form = document.querySelector('[data-form="samba-share"]');
      if (!form) return;
      form.reset();
      form.elements.name.readOnly = false;
      sambaFormMode(form, "Share a folder", "Share the folder", false);
    },
    async "samba-remove"(btn) {
      const name = btn.dataset.name;
      if (!confirm(`Stop sharing “${name}”? The folder and its files stay.`)) return;
      try {
        const r = await busy(btn, () => write("/api/samba/share/remove", { name }));
        if (r.warning) alert(`Removed, but ${r.warning}.`);
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "samba-browse"(btn) {
      const form = btn.closest("form");
      const picker = form?.querySelector("[data-picker]");
      if (!picker) return;
      // Browse from the folder typed, or from the top.
      const start = btn.dataset.path ?? "";
      const typed = form.elements.path.value.trim();
      const path = btn.closest("[data-picker]") ? start : typed.startsWith("/") ? typed : "";
      try {
        const r = await busy(btn, () => sambaBrowse(path));
        sambaPicker(picker, r, form);
      } catch (e) {
        if (path && !btn.closest("[data-picker]")) {
          // A typed folder that cannot be listed: start from the top.
          try {
            return sambaPicker(picker, await sambaBrowse(""), form);
          } catch {}
        }
        toast(explain(e), "no");
      }
    },
    "samba-pick"(btn) {
      const form = btn.closest("form");
      if (!form) return;
      form.elements.path.value = btn.dataset.path;
      const picker = form.querySelector("[data-picker]");
      if (picker) picker.hidden = true;
      if (!form.elements.name.value && !form.elements.name.readOnly) {
        const last = btn.dataset.path.split("/").pop() || "";
        form.elements.name.value = last.replace(/[^A-Za-z0-9_.-]/g, "-").replace(/^[^A-Za-z0-9]+/, "").slice(0, 32);
      }
      form.elements.name.focus();
    },
    "samba-close"(btn) {
      const picker = btn.closest("[data-picker]");
      if (picker) picker.hidden = true;
    },
    async "samba-user-set"(btn) {
      const enabled = btn.dataset.enabled === "true";
      try {
        await busy(btn, () => write("/api/samba/user/set", { user: btn.dataset.user, enabled }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "samba-user-remove"(btn) {
      const user = btn.dataset.user;
      if (!confirm(`Remove ${user}'s Samba password? They can no longer connect to shares.`)) return;
      try {
        await busy(btn, () => write("/api/samba/user/remove", { user }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    // --- Variables (plan 278) --------------------------------------------------
    "env-edit"(btn) {
      const form = document.querySelector('[data-form="env"]');
      if (!form) return;
      const el = form.elements;
      el.scope.value = btn.dataset.scope;
      el.unit.value = btn.dataset.unit || "";
      el.key.value = btn.dataset.key;
      el.value.value = btn.dataset.value || "";
      el.secret.checked = btn.dataset.secret === "true";
      envScope(form);
      form.closest(".card")?.scrollIntoView({ behavior: "smooth", block: "start" });
      el.value.focus();
    },
    async "env-remove"(btn) {
      const { scope, unit, key } = btn.dataset;
      let restart = false;
      if (scope === "service") {
        if (!confirm(`Remove ${key} from ${unit}?`)) return;
        restart = confirm(`Restart ${unit} now, so it runs without ${key}? (Cancel leaves it running as it is until it next starts.)`);
      } else if (!confirm(`Remove ${key}?`)) return;
      try {
        await busy(btn, () => write("/api/env/remove", { scope, unit, key, restart }));
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    // --- AI tools on CPA (plan 279) -----------------------------------------------
    async "cpa-test"(btn) {
      const out = document.querySelector("[data-cpa-result]");
      if (out) out.textContent = "Asking CPA for its models…";
      try {
        const r = await busy(btn, () => write("/api/cpa/test", {}));
        const some = (r.models || []).slice(0, 6).join(", ");
        if (out) out.textContent = `CPA answered: ${r.count} model${r.count === 1 ? "" : "s"}${some ? ` (${some}${r.count > 6 ? ", …" : ""})` : ""}.`;
      } catch (e) {
        if (out) out.textContent = "";
        toast(explain(e), "no");
      }
    },
    async "cpa-repair"(btn) {
      const harness = btn.dataset.harness;
      const on = btn.dataset.on === "true";
      const telemetry = document.querySelector(`[data-telemetry="${CSS.escape(harness)}"]`);
      if (!on && !confirm("Take it off CPA system-wide? Each user's own settings decide again.")) return;
      try {
        const r = await busy(btn, () =>
          write("/api/cpa/repair", { harness, on, telemetry_off: !!telemetry?.checked }),
        );
        if (r.changed === false) toast("Nothing to change.");
        location.reload();
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    // --- The Drivetek Connect door (plan 289) ---------------------------------------------
    async "door-code"(btn) {
      try {
        const r = await busy(btn, () => write("/api/door/code", { door: btn.dataset.door }));
        doorResult(r, false);
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "newt-update"(btn) {
      try {
        const r = await busy(btn, async () => {
          await newtReady((t) => toast(t));
          return write("/api/door/newt/update", {});
        });
        toast(r.summary || "newt is the pinned version.");
        setTimeout(() => location.reload(), 1500);
      } catch (e) {
        toast(explain(e), "no");
      }
    },
    async "door-close"(btn) {
      const ours = btn.dataset.ours === "true";
      let resource_removed = false;
      if (ours) {
        if (!confirm("Close the Drivetek Connect door? newt stops and its credentials are removed, and the console restarts, which signs you out here.")) return;
      } else {
        if (!confirm("Is the console's resource removed in Drivetek Connect? Closing frees its port, which another user here could then take.")) return;
        resource_removed = true;
      }
      try {
        const r = await busy(btn, () => write("/api/door/drivetek-connect/close", { resource_removed }));
        toast(r.summary || "The door is closed.");
        // The console restarts onto its doors two seconds after answering.
        setTimeout(() => location.reload(), 4000);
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

  // The share form says whether it adds a share or changes one.
  function sambaFormMode(form, title, submit, editing) {
    const card = form.closest(".card");
    const t = card?.querySelector("[data-form-title]");
    if (t) t.textContent = title;
    const label = form.querySelector("[data-submit-label]");
    if (label) label.textContent = submit;
    const cancel = form.querySelector('[data-action="samba-new"]');
    if (cancel) cancel.hidden = !editing;
    showError(form, "");
  }

  async function sambaBrowse(path) {
    return post("/api/samba/browse", { path });
  }

  // The folder picker, built from the helper's answer with textContent
  // only: a folder's name is never markup.
  function sambaPicker(picker, r, form) {
    picker.replaceChildren();
    const head = document.createElement("div");
    head.className = "picker-head";
    const where = document.createElement("span");
    where.className = "mono";
    where.textContent = r.path || "Where folders may be shared";
    head.append(where);
    const close = document.createElement("button");
    close.type = "button";
    close.className = "btn small ghost";
    close.dataset.action = "samba-close";
    close.textContent = "Close";
    head.append(close);
    picker.append(head);
    const list = document.createElement("ul");
    list.className = "picker-list";
    const item = (label, action, path, cls = "") => {
      const li = document.createElement("li");
      const b = document.createElement("button");
      b.type = "button";
      b.className = `picker-item ${cls}`;
      b.dataset.action = action;
      b.dataset.path = path;
      b.textContent = label;
      li.append(b);
      list.append(li);
    };
    if (r.parent !== null && r.parent !== undefined) item("↑ Up", "samba-browse", r.parent, "muted");
    for (const d of r.dirs || []) {
      const full = r.path ? `${r.path}/${d}` : d;
      item(r.path ? d : full, "samba-browse", full);
    }
    if (!(r.dirs || []).length) {
      const li = document.createElement("li");
      li.className = "empty";
      li.textContent = "No folders here.";
      list.append(li);
    }
    picker.append(list);
    if (r.more) {
      const more = document.createElement("p");
      more.className = "hint";
      more.textContent = "Only the first 200 folders are listed: type the rest of the path.";
      picker.append(more);
    }
    // The top level lists the roots themselves, which cannot be shared.
    if (r.path && !(r.roots || []).includes(r.path) && r.parent !== "") {
      const use = document.createElement("button");
      use.type = "button";
      use.className = "btn primary small";
      use.dataset.action = "samba-pick";
      use.dataset.path = r.path;
      use.textContent = `Share ${r.path}`;
      picker.append(use);
    }
    picker.hidden = false;
    form.elements.path.value = r.path || form.elements.path.value;
  }

  // What the variables form shows for its scope, and when a change applies.
  const ENV_APPLIES = {
    login: "Applies to each new login shell.",
    session: "Applies when you next log in to the desktop.",
    hyprland: "Applies when you next log in to Hyprland, to it and every app it starts. Your own ~/.config/uwsm files win over it.",
    service: "Applies when the service next starts, or now with Restart.",
    environment: "Applies when you next log in. Other lines of /etc/environment stay as they are.",
  };
  function envScope(form) {
    const scope = form.elements.scope.value;
    for (const el of form.querySelectorAll("[data-service-only]")) el.hidden = scope !== "service";
    if (scope !== "service") form.elements.secret.checked = false;
    form.elements.value.type = form.elements.secret.checked ? "password" : "text";
    const applies = form.querySelector("[data-env-applies]");
    if (applies) applies.textContent = ENV_APPLIES[scope] || "";
  }
  document.addEventListener("change", (ev) => {
    const form = ev.target.closest('[data-form="env"]');
    if (form && (ev.target.name === "scope" || ev.target.name === "secret")) envScope(form);
  });

  // newt's download runs on its own (plan 289 review, finding 1): start it,
  // then ask until it is done. Resolves once newt is the pinned one, or the
  // download ended and the next step can check it.
  async function newtReady(note) {
    const started = await write("/api/door/newt/fetch", {});
    if (started.ready) return;
    const until = Date.now() + 6 * 60 * 1000;
    while (Date.now() < until) {
      note?.("Downloading newt…");
      await new Promise((r) => setTimeout(r, 2000));
      const st = await post("/api/door/status", {});
      const n = st.drivetek_connect?.newt || {};
      if (n.current || !n.fetching) return;
    }
    throw new Error("newt took longer than six minutes to download: try again.");
  }

  // What opening the door, or a new code, says: the address, and the code
  // that adds a passkey there.
  function doorResult(r, opened) {
    const box = document.querySelector("[data-door-result]");
    if (!box) return;
    box.replaceChildren();
    const line = (text) => {
      const p = document.createElement("p");
      p.textContent = text;
      box.append(p);
      return p;
    };
    if (opened) {
      line(r.summary || "The Drivetek Connect door is open.");
      line("The console restarts in a moment and signs you out here: sign in again with your passkey.");
    }
    if (r.code) {
      const minutes = r.expires ? Math.max(1, Math.round((r.expires * 1000 - Date.now()) / 60000)) : 10;
      const p = line("");
      p.append("On a device with the Drivetek Connect app connected, open ");
      const a = document.createElement("a");
      a.href = r.url;
      a.textContent = r.url;
      p.append(a, `, choose "New device, or lost your passkey?", and type this code within ${minutes} minutes:`);
      const code = line(r.code);
      code.className = "code-big";
      const copy = document.createElement("button");
      copy.type = "button";
      copy.className = "btn small";
      copy.dataset.copy = r.code;
      copy.textContent = "Copy the code";
      box.append(copy);
    } else if (opened) {
      line("This machine has no owner to add a passkey for: claim it first with sudo haseen console claim.");
    }
    box.hidden = false;
    box.scrollIntoView({ behavior: "smooth", block: "nearest" });
  }

  const forms = {
    async door(form) {
      const el = form.elements;
      const value = (n) => el[n].value.trim();
      const body = {
        name: value("name").toLowerCase(),
        endpoint: value("endpoint").toLowerCase().replace(/\/+$/, ""),
        site_id: value("site_id"),
        secret: value("secret"),
        grant: value("grant"),
        user_id: value("user_id"),
      };
      if (!/^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/.test(body.name) || !body.name.includes(".")) {
        return showError(form, "The address is a full name, as console-luna.example.org.");
      }
      if (!/^https:\/\/[a-z0-9.-]+(:[0-9]+)?$/i.test(body.endpoint)) {
        return showError(form, "The Drivetek Connect server is its address, as https://connect.example.org.");
      }
      if (!/^[A-Za-z0-9]{1,64}$/.test(body.site_id) || !/^[A-Za-z0-9]{8,128}$/.test(body.secret)) {
        return showError(form, "Copy the site's ID and secret exactly as Drivetek Connect showed them.");
      }
      if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(body.grant) || !body.user_id) {
        return showError(form, "Give your Drivetek Connect user's email and ID.");
      }
      showError(form, "");
      const button = form.querySelector("button[type=submit]");
      const status = form.querySelector("[data-door-status]");
      const note = (text) => {
        if (status) {
          status.textContent = text;
          status.hidden = !text;
        }
      };
      try {
        const r = await busy(button, async () => {
          await newtReady(note);
          note("Opening the door. Confirm with your passkey if it asks.");
          return write("/api/door/drivetek-connect/open", body);
        });
        note("");
        el.secret.value = "";
        form.closest("details")?.removeAttribute("open");
        doorResult(r, true);
      } catch (e) {
        note("");
        showError(form, explain(e));
      }
    },
    async cpa(form) {
      const base_url = form.elements.base_url.value.trim().replace(/\/+$/, "");
      const key = form.elements.key.value.trim();
      if (!/^https?:\/\/[^\s"'`$\\]+$/.test(base_url)) {
        return showError(form, "The address is a plain URL, as http://cpa.example.lan:8317.");
      }
      showError(form, "");
      try {
        const r = await busy(form.querySelector("button[type=submit]"), () => write("/api/cpa/set", { base_url, key }));
        form.elements.key.value = "";
        if (r.changed === false) toast("Nothing to change.");
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async env(form) {
      const el = form.elements;
      const body = {
        scope: el.scope.value,
        unit: el.scope.value === "service" ? el.unit.value.trim() : "",
        key: el.key.value.trim(),
        value: el.value.value,
        secret: el.scope.value === "service" && el.secret.checked,
        restart: el.scope.value === "service" && el.restart.checked,
      };
      if (!/^[A-Za-z_][A-Za-z0-9_]{0,63}$/.test(body.key)) {
        return showError(form, "A name is letters, digits and underscores, not starting with a digit.");
      }
      if (body.secret && !body.value) {
        return showError(form, "Type the secret's value again: it is never shown.");
      }
      if (body.scope === "service" && !body.unit.endsWith(".service")) {
        return showError(form, "Name the service in full, as caddy.service.");
      }
      if (body.scope === "environment" && body.value.includes("#")) {
        return showError(form, "A value in /etc/environment has no #: pam reads the rest as a comment.");
      }
      if (!["login", "hyprland"].includes(body.scope) && (/[$\\"'`]/.test(body.value) || body.value.trim() !== body.value)) {
        return showError(form, "Outside login shells and Hyprland a value has no $, \\, quotes or backticks, and no space at either end.");
      }
      showError(form, "");
      try {
        const r = await busy(form.querySelector("button[type=submit]"), () => write("/api/env/set", body));
        if (r.changed === false) toast("Nothing to change.");
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async "samba-service"(form) {
      const el = form.elements;
      const body = { running: el.running.checked, at_boot: el.at_boot.checked };
      if (!body.running && !confirm("Stop Samba? Every shared folder goes offline until it is on again.")) return;
      showError(form, "");
      try {
        const r = await busy(form.querySelector("button[type=submit]"), () => write("/api/samba/service", body));
        if (r.changed === false) toast("Nothing to change.");
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async "samba-share"(form) {
      const el = form.elements;
      const share = {
        name: el.name.value.trim(),
        path: el.path.value.trim().replace(/\/+$/, ""),
        comment: el.comment.value.trim(),
        read_only: el.read_only.checked,
        guest: el.guest.checked,
        valid_users: el.valid_users.value.split(/[\s,]+/).filter(Boolean),
        force_group: el.force_group.value.trim(),
        create_mask: el.create_mask.value.trim(),
      };
      if (!/^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/.test(share.name)) {
        return showError(form, "A name is up to 32 letters, digits, dots, dashes or underscores.");
      }
      if (!share.path.startsWith("/")) return showError(form, "Pick a folder, or type its full path.");
      if (share.create_mask && !/^[0-7]{3,4}$/.test(share.create_mask)) {
        return showError(form, "New files' permissions are octal, as 0664.");
      }
      if (share.guest && share.valid_users.length) {
        return showError(form, "A share open to guests cannot also name who may connect.");
      }
      if (share.guest && !share.read_only && !confirm("Let anyone on the network change files without a password?")) return;
      showError(form, "");
      try {
        const r = await busy(form.querySelector("button[type=submit]"), () => write("/api/samba/share", share));
        if (r.changed === false) toast("Nothing to change.");
        if (r.warning) alert(`Saved, but ${r.warning}.`);
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
    async "samba-user"(form) {
      const user = form.elements.user.value;
      const password = form.elements.password.value;
      if ([...password].length < 8) return showError(form, "The password is at least 8 characters.");
      showError(form, "");
      try {
        await busy(form.querySelector("button[type=submit]"), () => write("/api/samba/user/add", { user, password }));
        form.elements.password.value = "";
        location.reload();
      } catch (e) {
        showError(form, explain(e));
      }
    },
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

  // Seven sections do not fit a phone's width: the tab bar scrolls, and
  // the page's own tab is brought into view.
  document.querySelector('.tabbar [aria-current="page"]')?.scrollIntoView({ block: "nearest", inline: "center" });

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
