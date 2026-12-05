{
  // Hero: switching tabs in the family file shows that person's records.
  const people = [
    { name: 'Alex Morgan', initials: 'AM', rel: 'Self, blood group B+', color: '#534AB7', docs: [
      ['National ID card', 'ok', 'Valid to Mar 2031'],
      ['Passport', 'soon', 'Expires in 24 days'],
      ['Driving licence', 'ok', 'Valid to Aug 2028'],
      ['Car registration', 'late', 'Road tax overdue'],
      ['Blood test results', 'none', '2 files'],
    ] },
    { name: 'Sam Morgan', initials: 'SM', rel: 'Spouse, blood group O+', color: '#0F6E56', docs: [
      ['National ID card', 'ok', 'Valid to Jan 2033'],
      ['Passport', 'ok', 'Valid to Jun 2029'],
      ['Driving licence', 'soon', 'Expires 2 Mar'],
      ['Health insurance', 'ok', 'Valid to Dec 2027'],
      ['Marriage certificate', 'none', '1 file'],
    ] },
    { name: 'Mia Morgan', initials: 'MM', rel: 'Daughter, blood group B+', color: '#D85A30', docs: [
      ['Birth certificate', 'none', '2 files'],
      ['Vaccination card', 'soon', 'Next dose 28 Dec'],
      ['Passport', 'ok', 'Valid to Apr 2030'],
      ['Pediatric visit', 'none', '14 Nov, 2 files'],
    ] },
    { name: 'Rose Morgan', initials: 'RM', rel: 'Grandma, blood group A+', color: '#185FA5', docs: [
      ['National ID card', 'late', 'Expired in October'],
      ['Health insurance', 'soon', 'Renews 14 Feb'],
      ['Prescriptions', 'none', '3 files'],
      ['Blood pressure log', 'none', 'Note'],
    ] },
  ];

  const file = document.querySelector('[data-file]');
  if (file) {
    const tabs = [...file.querySelectorAll('[role="tab"]')];
    const sheet = file.querySelector('.sheet');
    const list = file.querySelector('[data-docs]');
    const show = (i) => {
      const p = people[i];
      tabs.forEach((t, j) => {
        t.setAttribute('aria-selected', String(i === j));
        t.tabIndex = i === j ? 0 : -1;
      });
      sheet.style.setProperty('--tc', p.color);
      file.querySelector('[data-name]').textContent = p.name;
      file.querySelector('[data-initials]').textContent = p.initials;
      file.querySelector('[data-rel]').textContent = p.rel;
      list.classList.remove('swap');
      list.replaceChildren(...p.docs.map(([doc, kind, label]) => {
        const li = document.createElement('li');
        const a = document.createElement('span');
        a.className = 'doc';
        a.textContent = doc;
        const b = document.createElement('span');
        b.className = `chip ${kind}`;
        b.textContent = label;
        li.append(a, b);
        return li;
      }));
      void list.offsetWidth; // restart the small entrance animation
      list.classList.add('swap');
    };
    tabs.forEach((t, i) => {
      t.addEventListener('click', () => show(i));
      t.addEventListener('keydown', (e) => {
        const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
        if (!d) return;
        const n = (i + d + tabs.length) % tabs.length;
        tabs[n].focus();
        show(n);
      });
    });
    tabs.forEach((t, j) => (t.tabIndex = j === 0 ? 0 : -1));
  }
}

// Contact form: saved to the `feedback` collection in RecKip Vault's Firestore
// (create-only rules). The deploy fills in the project from app/lib/cloud/cloud_config.dart.
{
  const API_KEY = '__FIREBASE_API_KEY__';
  const PROJECT = '__FIREBASE_PROJECT_ID__';
  const ready = API_KEY && !API_KEY.startsWith('__') && PROJECT && !PROJECT.startsWith('__');
  const form = document.getElementById('contact-form');
  const status = form && form.querySelector('.form-status');
  const say = (text, kind) => {
    status.textContent = text;
    status.dataset.kind = kind || '';
  };
  form && form.addEventListener('input', () => status.dataset.kind === 'ok' && say(''));
  form &&
    form.addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = new FormData(form);
      const message = String(f.get('message') || '').trim();
      const email = String(f.get('email') || '').trim();
      const kind = String(f.get('kind') || 'feedback');
      if (f.get('website')) return say('Thanks, your message was sent.', 'ok'); // bot
      if (!message) {
        form.message.focus();
        return say('Write a message before sending.', 'error');
      }
      if (email && !form.email.checkValidity()) {
        form.email.focus();
        return say('Check the email address, or leave it empty.', 'error');
      }
      if (!ready) {
        // Not connected yet: open a prefilled GitHub issue instead.
        const title = encodeURIComponent(kind[0].toUpperCase() + kind.slice(1) + ': ' + message.slice(0, 60));
        window.open('https://github.com/RecKip/reckipvault-app/issues/new?title=' + title + '&body=' + encodeURIComponent(message), '_blank', 'noopener');
        return say('Opened GitHub so you can post it there.', 'ok');
      }
      const button = form.querySelector('button[type=submit]');
      button.disabled = true;
      say('Sending…');
      const str = (v) => ({ stringValue: v });
      try {
        const res = await fetch(
          'https://firestore.googleapis.com/v1/projects/' + PROJECT + '/databases/(default)/documents/feedback?key=' + API_KEY,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              fields: {
                kind: str(kind),
                name: str(String(f.get('name') || '').trim().slice(0, 100)),
                email: str(email.slice(0, 200)),
                message: str(message.slice(0, 2000)),
                source: str('website'),
                createdAt: { timestampValue: new Date().toISOString() },
              },
            }),
          },
        );
        if (!res.ok) throw new Error(String(res.status));
        form.reset();
        say(email ? 'Thanks, your message was sent. We’ll reply by email.' : 'Thanks, your message was sent.', 'ok');
      } catch {
        say('Your message wasn’t sent. Check your connection and try again.', 'error');
      } finally {
        button.disabled = false;
      }
    });
}

