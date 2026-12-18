/* ============================================================
   ACADEMIX — دوال مشتركة لكل الصفحات
   ============================================================ */
const sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY);

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtEGP = (n) => (n == null || n === '' ? '—' : Number(n).toLocaleString('en-US') + ' ج.م');
const fmtDate = (d) => d ? new Date(d).toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric' }) : '—';

function toast(msg, type = 'ok') {
  let t = $('#toast');
  if (!t) { t = document.createElement('div'); t.id = 'toast'; document.body.appendChild(t); }
  t.textContent = msg;
  t.className = 'show ' + type;
  clearTimeout(t._timer);
  t._timer = setTimeout(() => t.classList.remove('show'), 3500);
}

/* تحويل أي رابط يوتيوب (watch / youtu.be / embed) إلى رابط تضمين */
function ytEmbed(url) {
  if (!url) return '';
  const m = String(url).match(/(?:v=|youtu\.be\/|embed\/|shorts\/)([A-Za-z0-9_-]{6,})/);
  if (m) return 'https://www.youtube.com/embed/' + m[1];
  return '';
}

/* ---------- Auth ---------- */
async function currentUser() {
  const { data } = await sb.auth.getUser();
  return data.user || null;
}
async function currentProfile() {
  const u = await currentUser();
  if (!u) return null;
  const { data } = await sb.from('profiles').select('*').eq('id', u.id).single();
  return data || { id: u.id, email: u.email, full_name: '', role: 'student' };
}
async function isAdmin() {
  const p = await currentProfile();
  return p && p.role === 'admin';
}
async function requireAuth(redirectTo = 'auth.html') {
  const u = await currentUser();
  if (!u) { location.href = redirectTo; return null; }
  return u;
}

/* ---------- Settings / Prices ---------- */
let _settingsCache = null;
async function loadSettings(force = false) {
  if (_settingsCache && !force) return _settingsCache;
  const { data } = await sb.from('settings').select('key,value');
  const map = {};
  (data || []).forEach(r => { map[r.key] = r.value; });
  _settingsCache = map;
  return map;
}
async function getCoursePrice(courseId) {
  const { data } = await sb.from('course_prices').select('price_egp').eq('course_id', courseId).single();
  return data ? Number(data.price_egp) : 0;
}
async function getAllCoursePrices() {
  const { data } = await sb.from('course_prices').select('course_id,price_egp');
  const map = {};
  (data || []).forEach(r => { map[r.course_id] = Number(r.price_egp); });
  return map;
}

/* ---------- Subscriptions / Access ---------- */
async function myActiveSubs() {
  const u = await currentUser();
  if (!u) return [];
  const { data } = await sb.from('subscriptions').select('*').eq('student_id', u.id).eq('status', 'active');
  const now = new Date();
  return (data || []).filter(s => !s.expires_at || new Date(s.expires_at) > now);
}
async function isBanned() {
  const p = await currentProfile();
  return !!(p && p.is_banned);
}
async function canAccess(courseId) {
  if (await isBanned()) return false;
  const subs = await myActiveSubs();
  return subs.some(s => s.is_bundle || s.course_id === courseId);
}
async function myDoneLessonIds() {
  const u = await currentUser();
  if (!u) return new Set();
  const { data } = await sb.from('progress').select('lesson_id').eq('student_id', u.id).eq('is_done', true);
  return new Set((data || []).map(r => r.lesson_id));
}

/* ---------- Header (auth area) ---------- */
async function renderHeader() {
  const area = $('#authArea');
  if (!area) return;
  const u = await currentUser();
  if (!u) {
    area.innerHTML = '<a class="btn btn-primary" href="auth.html">سجّل دخول</a>';
    return;
  }
  const p = await currentProfile();
  const admin = p && p.role === 'admin';
  area.innerHTML =
    '<a class="btn btn-ghost" href="account.html">حسابي</a>' +
    (admin ? '<a class="btn btn-ghost" href="admin.html">لوحة الأدمن</a>' : '') +
    '<button class="btn btn-outline" id="logoutBtn">خروج</button>';
  $('#logoutBtn').onclick = async () => { await sb.auth.signOut(); location.href = 'index.html'; };
}
/* ---------- المظهر: فاتح / داكن ---------- */
const THEME_KEY = 'academix-theme';
function applyTheme(theme) {
  document.documentElement.setAttribute('data-theme', theme);
  try { localStorage.setItem(THEME_KEY, theme); } catch (e) {}
  const btn = $('#themeToggle');
  if (btn) btn.textContent = theme === 'dark' ? '☀️ فاتح' : '🌙 داكن';
}
function initTheme() {
  let theme = 'light';
  try { theme = localStorage.getItem(THEME_KEY) || 'light'; } catch (e) {}
  if (theme !== 'dark') theme = 'light';
  applyTheme(theme);
  const btn = $('#themeToggle');
  if (btn) btn.onclick = () => applyTheme(document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark');
}
document.addEventListener('DOMContentLoaded', () => { initTheme(); renderHeader(); });
