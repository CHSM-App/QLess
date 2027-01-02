// Moved out of admin-panel.html so the Content-Security-Policy can forbid inline scripts.
(function () {
  var TOKEN_KEY = 'qless_admin_token';
  var $ = function (id) { return document.getElementById(id); };

  var all = [];            // every doctor from /admin/doctors/all
  var sortKey = 'joined', sortDir = -1, pendingOnly = false, current = null;

  function token() { return localStorage.getItem(TOKEN_KEY); }
  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c];
    });
  }
  function fmt(s) { return s ? new Date(s).toLocaleString('en-IN') : '—'; }
  function ago(s) {
    if (!s) return '<span class="chip gray">never</span>';
    var d = (Date.now() - new Date(s).getTime()) / 86400000;
    var label = d < 1 ? 'today' : d < 2 ? 'yesterday' : Math.floor(d) + ' days ago';
    return '<span class="chip ' + (d < 3 ? 'green' : d < 14 ? 'amber' : 'red') + '">' + label + '</span>';
  }
  // Same wording as the Vittam dashboard: "N sent · M failed". QLess always sends
  // through the WhatsApp API, so there is no mode switch — the chip is fixed.
  function waText(sent, failed) {
    return (sent || 0) + ' sent' + (failed ? ' · ' + failed + ' failed' : '');
  }
  function num(n) { return Number(n || 0).toLocaleString('en-IN'); }
  // Tokens left; no total = not limited.
  function aiText(d) {
    var used = num(d.ai_used) + ' used';
    if (d.ai_enabled === false || d.ai_enabled === 0) return '<span class="chip red">AI off</span><div class="biz-sub">' + used + '</div>';
    if (d.ai_tokens == null) return used + ' · no limit';
    var left = d.ai_tokens - d.ai_used;
    return (left <= 0 ? '<span class="chip red">finished</span>' : num(left) + ' left') + '<div class="biz-sub">' + used + '</div>';
  }
  function status(d) { return d.active_status ? 'Rejected' : d.is_verified ? 'Pending' : 'Approved'; }
  function statusChip(d) {
    var s = status(d);
    return '<span class="chip ' + (s === 'Approved' ? 'green' : s === 'Pending' ? 'amber' : 'red') + '">' + s + '</span>';
  }

  function toast(msg, bad) {
    var t = $('toast');
    t.textContent = msg;
    t.className = 'show' + (bad ? ' bad' : '');
    setTimeout(function () { t.className = ''; }, 2800);
  }

  function showApp() {
    $('loginCard').style.display = 'none';
    $('app').style.display = 'block';
    load();
  }
  function showLogin() {
    localStorage.removeItem(TOKEN_KEY);
    $('app').style.display = 'none';
    closeDrawer();
    $('loginCard').style.display = 'block';
  }

  function api(path, opts) {
    opts = opts || {};
    opts.headers = Object.assign({}, opts.headers, {
      'Authorization': 'Bearer ' + token(),
      'Content-Type': 'application/json',
    });
    return fetch('/admin' + path, opts).then(function (res) {
      if (res.status === 401 || res.status === 403) {
        showLogin();
        throw new Error('Session expired. Please sign in again.');
      }
      return res.json().then(function (body) {
        if (!res.ok) throw new Error(body.error || body.message || 'Request failed');
        return body;
      });
    });
  }

  // ---- list ----
  function load() {
    $('globalError').textContent = '';
    Promise.all([api('/doctors/all'), api('/dashboard/stats')]).then(function (r) {
      all = r[0];
      var s = r[1];
      $('counts').innerHTML = '<b>' + s.doctors + '</b> doctors · <b>' + s.pending + '</b> pending · <b>' +
        s.patients + '</b> patients · <b>' + s.appointments_today + '</b> appts today (<b>' + s.appointments + '</b> total)';
      render();
    }).catch(function (e) { $('globalError').textContent = e.message; });
  }

  var sorters = {
    name:   function (d) { return (d.name || '').toLowerCase(); },
    mobile: function (d) { return d.mobile || ''; },
    clinic: function (d) { return (d.clinic_name || '').toLowerCase(); },
    status: function (d) { return status(d); },
    joined: function (d) { return d.created_at ? new Date(d.created_at).getTime() : 0; },
    last:   function (d) { return d.last_login_at ? new Date(d.last_login_at).getTime() : 0; },
    appts:  function (d) { return d.appt_count || 0; },
    staff:  function (d) { return d.staff_count || 0; },
    ai:     function (d) { return d.ai_tokens == null ? Infinity : d.ai_tokens - (d.ai_used || 0); },
    wa:     function (d) { return d.wa_sent_month || 0; },
  };

  function render() {
    var q = $('search').value.trim().toLowerCase();
    var rows = all.filter(function (d) {
      if (pendingOnly && status(d) !== 'Pending') return false;
      return !q || [d.name, d.mobile, d.clinic_name, d.email].join(' ').toLowerCase().indexOf(q) >= 0;
    });
    var key = sorters[sortKey];
    rows.sort(function (a, b) { var x = key(a), y = key(b); return (x < y ? -1 : x > y ? 1 : 0) * sortDir; });

    $('rows').innerHTML = rows.map(function (d) {
      return '<tr class="' + (status(d) === 'Pending' ? 'pending' : '') + '">' +
        '<td class="biz-name">' + esc(d.name || 'Unnamed') + '<div class="biz-sub">' + esc(d.specialization || '') + '</div></td>' +
        '<td>' + esc(d.mobile) + '</td>' +
        '<td>' + esc(d.clinic_name || '—') + '</td>' +
        '<td>' + statusChip(d) + '</td>' +
        '<td>' + esc(fmt(d.created_at)) + '</td>' +
        '<td>' + ago(d.last_login_at) + '</td>' +
        '<td>' + esc(d.appt_count || 0) + '</td>' +
        '<td>' + esc(d.staff_count || 0) + '</td>' +
        '<td>' + aiText(d) + '</td>' +
        '<td><span class="chip blue">api</span><div class="biz-sub">' + esc(waText(d.wa_sent_month, d.wa_failed_month)) + '</div></td>' +
        '<td>' + (d.device_info ? esc(d.device_info) : '<span class="muted">unknown</span>') + '</td>' +
        '<td><button class="manage" data-id="' + esc(d.doctor_id) + '">Manage</button></td></tr>';
    }).join('');
    $('empty').style.display = rows.length ? 'none' : 'block';
  }

  // ---- drawer ----
  function kv(k, v) { return '<div class="kv"><span class="k">' + k + '</span><span>' + v + '</span></div>'; }

  // Drawer: tokens used and left, and a set-balance box.
  function renderAi() {
    var d = current;
    if (!d) return;
    var on = !(d.ai_enabled === false || d.ai_enabled === 0);
    var limited = d.ai_tokens != null;
    $('dAi').innerHTML =
      '<div class="toggle-row"><span>AI enabled</span><label class="switch"><input type="checkbox" id="aiOn"' + (on ? ' checked' : '') + '><span class="slider"></span></label></div>' +
      kv('Tokens used', num(d.ai_used)) +
      kv('Total granted', limited ? num(d.ai_tokens) : 'no limit') +
      kv('Left', limited ? num(Math.max(d.ai_tokens - (d.ai_used || 0), 0)) : '—') +
      '<div style="display:flex;gap:8px;margin-top:10px">' +
      '<input class="search" id="aiInput" type="number" style="flex:1" min="0" aria-label="Tokens the doctor should have left" placeholder="Balance (tokens left)">' +
      '<button class="manage" id="aiSave">Set balance</button>' +
      (limited ? '<button class="manage" id="aiFree">No limit</button>' : '') + '</div>' +
      '<div class="biz-sub" style="margin-top:6px">10,00,000 tokens = about $0.10 of AI cost. Type the balance the doctor should have now: it replaces the old one. When tokens finish, or the switch is off, AI stops for this doctor and their receptionists.</div>';
  }
  $('dAi').addEventListener('change', function (e) {
    if (e.target.id !== 'aiOn' || !current) return;
    var doctor = current, on = e.target.checked;
    api('/doctors/' + doctor.doctor_id + '/ai-enabled', { method: 'PUT', body: JSON.stringify({ enabled: on }) })
      .then(function () { doctor.ai_enabled = on; toast(on ? 'AI turned on' : 'AI turned off'); render(); })
      .catch(function (err) { e.target.checked = !on; toast(err.message, true); });
  });
  $('dAi').addEventListener('click', function (e) {
    var button = e.target, free = button.id === 'aiFree';
    if ((button.id !== 'aiSave' && !free) || !current) return;
    var text = $('aiInput').value.trim();
    var balance = free ? null : Number(text);
    // an empty box must not read as 0 and wipe the balance
    if (!free && (text === '' || !Number.isInteger(balance) || balance < 0)) return toast('Enter the balance (0 or more)', true);
    var doctor = current;
    button.disabled = true;
    api('/doctors/' + doctor.doctor_id + '/ai-tokens', { method: 'POST', body: JSON.stringify({ balance: balance }) })
      .then(function (r) {
        doctor.ai_tokens = r.tokens;
        toast(free ? 'Limit removed' : 'Tokens updated');
        if (current === doctor) renderAi();
        render();
      }).catch(function (err) { button.disabled = false; toast(err.message, true); });
  });

  function openDrawer(id) {
    current = all.filter(function (d) { return String(d.doctor_id) === String(id); })[0];
    if (!current) return;
    var d = current;
    $('dName').textContent = d.name || 'Unnamed doctor';
    $('dMeta').textContent = '#' + d.doctor_id + ' · ' + d.mobile;
    $('dInfo').innerHTML = '<div class="muted">Loading…</div>';
    renderAi();
    $('dClinics').innerHTML = $('dStaff').innerHTML = $('dWa').innerHTML = $('dLogins').innerHTML = '<div class="muted">Loading…</div>';
    $('dFoot').innerHTML = '';
    $('overlay').classList.add('open');
    $('drawer').classList.add('open');

    api('/doctors/' + id + '/detail').then(function (r) {
      if (current !== d) return;
      var p = r.doctor;
      $('dInfo').innerHTML =
        kv('Status', statusChip(d)) + kv('Email', esc(p.email || '—')) +
        kv('Specialization', esc(p.specialization || '—')) + kv('Qualification', esc(p.qualification || '—')) +
        kv('License no', esc(p.license_no || '—')) + kv('Experience', p.experience != null ? esc(p.experience) + ' yrs' : '—') +
        kv('Joined', esc(fmt(d.created_at))) + kv('Last active', ago(d.last_login_at));
      $('dClinics').innerHTML = r.clinics.length ? r.clinics.map(function (c) {
        return kv(esc(c.clinic_name || c.clinic_id) + '<div class="biz-sub">' + esc(c.clinic_address || '') + '</div>',
          '₹' + esc(c.consultation_fee == null ? '—' : c.consultation_fee) +
          '<div class="biz-sub">' + esc(c.clinic_contact || '') + '</div>');
      }).join('') : '<div class="muted">No clinics.</div>';
      $('dWa').innerHTML = kv('WhatsApp this month', esc(waText(d.wa_sent_month, d.wa_failed_month))) +
        r.whatsapp.map(function (w) {
          return kv('<span class="muted">' + esc(w.purpose) + '</span>', esc(waText(w.sent_month, w.failed_month)) +
            '<div class="biz-sub">' + esc(waText(w.sent_total, w.failed_total)) + ' total</div>');
        }).join('');
      $('dStaff').innerHTML = r.staff.length ? r.staff.map(function (s) {
        return kv(esc(s.name || '—') + (s.active_status ? ' <span class="chip red">disabled</span>' : '') +
          '<div class="biz-sub">' + esc(s.mobile_no) + '</div>',
          esc(s.device_info || 'unknown') + '<div class="biz-sub">' + esc(fmt(s.last_login_at)) + '</div>');
      }).join('') : '<div class="muted">No receptionists.</div>';
    }).catch(function (e) { $('dInfo').textContent = e.message; });

    api('/doctors/' + id + '/logins').then(function (l) {
      if (current !== d) return;
      $('dLogins').innerHTML = l.length ? l.map(function (x) {
        return kv(esc(x.ip_address || '—') + '<div class="biz-sub">' + esc(x.device_info || x.user_agent || 'unknown') + '</div>',
          '<span class="muted">' + esc(fmt(x.created_at)) + '</span>');
      }).join('') : '<div class="muted">No logins recorded yet.</div>';
    }).catch(function (e) { $('dLogins').textContent = e.message; });

    if (status(d) === 'Rejected') {
      $('dFoot').innerHTML = '<button class="act ok" data-act="restore">Approve again</button>';
    } else if (status(d) === 'Pending') {
      $('dFoot').innerHTML = '<button class="act ok" data-act="verify">Approve</button>' +
        '<button class="act no" data-act="reject">Reject</button>';
    } else {
      $('dFoot').innerHTML = '<button class="act no" data-act="reject">Reject</button>';
    }
  }

  function closeDrawer() {
    $('overlay').classList.remove('open');
    $('drawer').classList.remove('open');
    current = null;
  }

  $('dFoot').addEventListener('click', function (e) {
    var act = e.target.getAttribute('data-act');
    if (!act || !current) return;
    if (act === 'reject' && !confirm('Reject and remove ' + (current.name || 'this doctor') + '?')) return;
    var btns = $('dFoot').querySelectorAll('button');
    btns.forEach(function (b) { b.disabled = true; });
    api('/doctors/' + current.doctor_id + '/' + act, { method: 'POST' })
      .then(function () { toast(act === 'reject' ? 'Doctor rejected' : 'Doctor approved'); closeDrawer(); load(); })
      .catch(function (err) { toast(err.message, true); btns.forEach(function (b) { b.disabled = false; }); });
  });

  // ---- wiring ----
  $('rows').addEventListener('click', function (e) {
    var id = e.target.getAttribute('data-id');
    if (id) openDrawer(id);
  });
  document.querySelector('thead').addEventListener('click', function (e) {
    var k = e.target.getAttribute('data-sort');
    if (!k) return;
    sortDir = k === sortKey ? -sortDir : 1;
    sortKey = k;
    render();
  });
  $('search').addEventListener('input', render);
  $('pendingBtn').addEventListener('click', function () {
    pendingOnly = !pendingOnly;
    this.classList.toggle('on', pendingOnly);
    render();
  });
  $('refreshBtn').addEventListener('click', load);
  $('logoutBtn').addEventListener('click', showLogin);
  $('dClose').addEventListener('click', closeDrawer);
  $('overlay').addEventListener('click', closeDrawer);

  $('loginForm').addEventListener('submit', function (e) {
    e.preventDefault();
    $('loginError').textContent = '';
    $('loginBtn').disabled = true;
    fetch('/admin/login', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: $('username').value.trim(), password: $('password').value }),
    }).then(function (res) {
      return res.json().then(function (body) { return { ok: res.ok, body: body }; });
    }).then(function (r) {
      if (!r.ok) throw new Error(r.body.error || 'Login failed');
      localStorage.setItem(TOKEN_KEY, r.body.accessToken);
      showApp();
    }).catch(function (err) {
      $('loginError').textContent = err.message;
    }).finally(function () {
      $('loginBtn').disabled = false;
    });
  });

  if (token()) { showApp(); } else { showLogin(); }
})();
