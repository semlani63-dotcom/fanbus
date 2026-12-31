import { config } from './config.js';
import { validConfig, amount, money, dateText, storagePath, messageFor } from './helpers.js';

const $ = id => document.getElementById(id);
const base = String(config.supabaseUrl || '').replace(/\/$/, '');
const state = { session: null, timer: null, busy: false, generation: 0, driverPage: 0, tripPage: 0, tripTotal: 0, auditPage: 0, prices: {}, paymentSettingsVersion: null, selected: null, requestId: null, driverTotal: 0, auditTotal: 0 };
const statusLabels = { pending: 'قيد المراجعة', approved: 'مقبول', rejected: 'مرفوض' };
const planLabels = { monthly: 'شهري', annual: 'سنوي' };
const actionLabels = { driver_review: 'مراجعة سائق', prices_updated: 'تعديل أسعار', subscription_activated: 'تفعيل اشتراك', trip_submitted: 'طلب نشر رحلة', trip_review: 'مراجعة رحلة', payment_settings_updated: 'تعديل تعليمات الدفع' };

function notice(text, error = false) {
  $('notice').textContent = text;
  $('notice').className = error ? 'error' : '';
}
function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}
function button(text, handler, className) {
  const node = element('button', text, className);
  node.type = 'button';
  node.addEventListener('click', () => run(() => handler(node)));
  return node;
}
function clearSession() {
  state.generation += 1;
  clearTimeout(state.timer);
  state.session = null;
  state.selected = null;
  state.requestId = null;
  state.prices = {};
  state.paymentSettingsVersion = null;
  $('baridimobInstructions').value = '';
  $('adminWhatsapp').value = '';
  $('paymentSettingsUpdated').textContent = '';
  $('savePaymentSettings').disabled = true;
  $('driverList').replaceChildren();
  $('auditList').replaceChildren();
  $('tripList').replaceChildren();
  $('monthlyPrice').value = '';
  $('annualPrice').value = '';
  $('paymentNote').value = '';
  $('paymentVerified').checked = false;
  if ($('activationDialog').open) $('activationDialog').close();
  $('dashboard').hidden = true;
  $('logout').hidden = true;
  $('loginPanel').hidden = false;
}
async function request(path, { method = 'POST', body, token, generation = state.generation } = {}) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 20000);
  try {
    const response = await fetch(base + path, {
      method, cache: 'no-store', credentials: 'omit', redirect: 'error', signal: controller.signal,
      headers: { apikey: config.publishableKey, 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
      ...(body === undefined ? {} : { body: JSON.stringify(body) })
    });
    if (generation !== state.generation) throw new Error('LOGIN_REQUIRED');
    const text = await response.text();
    let data = null;
    if (text) {
      try { data = JSON.parse(text); } catch { throw new Error('INVALID_RESPONSE'); }
    }
    if (!response.ok) {
      if (response.status === 401 && token) clearSession();
      throw new Error(data?.message || data?.msg || data?.error_description || 'REQUEST_FAILED');
    }
    return data;
  } catch (error) {
    if (error.name === 'AbortError') throw new Error('TIMEOUT');
    throw error;
  } finally { clearTimeout(timer); }
}
async function rpc(name, args = {}) {
  if (!state.session || Date.now() >= state.session.expiresAt) {
    clearSession();
    throw new Error('LOGIN_REQUIRED');
  }
  return request('/rest/v1/rpc/' + name, { body: args, token: state.session.token });
}
async function run(task) {
  if (state.busy) return;
  state.busy = true;
  document.body.setAttribute('aria-busy', 'true');
  try { await task(); }
  catch (error) { notice(messageFor(error), true); }
  finally { state.busy = false; document.body.removeAttribute('aria-busy'); }
}
async function loadPaymentSettings() {
  state.paymentSettingsVersion = null;
  $('savePaymentSettings').disabled = true;
  $('baridimobInstructions').disabled = true;
  $('adminWhatsapp').disabled = true;
  try {
    const rows = await request('/rest/v1/fanbus_payment_settings?select=baridimob_instructions,whatsapp_phone,version,updated_at&singleton=eq.true', {method:'GET',token:state.session.token});
    if (!Array.isArray(rows) || rows.length !== 1) throw new Error('PAYMENT_SETTINGS_NOT_CONFIGURED');
    const row = rows[0];
    if (!Number.isInteger(row.version) || row.version < 0 ||
      (row.baridimob_instructions !== null && typeof row.baridimob_instructions !== 'string') ||
      (row.whatsapp_phone !== null && typeof row.whatsapp_phone !== 'string')) throw new Error('INVALID_RESPONSE');
    state.paymentSettingsVersion = row.version;
    $('baridimobInstructions').value = row.baridimob_instructions ?? '';
    $('adminWhatsapp').value = row.whatsapp_phone ?? '';
    $('paymentSettingsUpdated').textContent = 'آخر حفظ: ' + dateText(row.updated_at);
  } finally {
    const ready = state.paymentSettingsVersion !== null && state.session !== null;
    $('savePaymentSettings').disabled = !ready;
    $('baridimobInstructions').disabled = !ready;
    $('adminWhatsapp').disabled = !ready;
  }
}
$('readPaymentSettings').addEventListener('click', () => run(async () => {
  if (!window.confirm('قراءة الإعدادات المحفوظة ستستبدل أي تعديل غير محفوظ في هذين الحقلين. متابعة؟')) return;
  await loadPaymentSettings();
}));
$('paymentSettingsForm').addEventListener('submit', event => {
  event.preventDefault();
  run(async () => {
    if (state.paymentSettingsVersion === null) throw new Error('PAYMENT_SETTINGS_NOT_LOADED');
    const instructions = $('baridimobInstructions').value.trim();
    const whatsapp = $('adminWhatsapp').value.trim().replace(/[ ()-]/g,'');
    if (instructions.length > 2000 || Boolean(instructions) !== Boolean(whatsapp) ||
      (whatsapp && !/^\+[1-9][0-9]{7,14}$/.test(whatsapp))) throw new Error('INVALID_PAYMENT_SETTINGS');
    if (!window.confirm(instructions ? 'حفظ هذه المعلومات وإظهارها لأصحاب الحافلات؟ تأكد من جهة التحويل ورقم واتساب.' : 'إخفاء تعليمات التحويل ورقم واتساب الإدارة؟')) return;
    try {
      const result = await rpc('fanbus_set_payment_settings', {p_instructions:instructions,p_whatsapp:whatsapp,p_expected_version:state.paymentSettingsVersion});
      if (!result || !Number.isInteger(result.version)) throw new Error('INVALID_RESPONSE');
    } catch (error) {
      state.paymentSettingsVersion = null;
      $('savePaymentSettings').disabled = true;
      throw error;
    }
    await loadPaymentSettings();
    notice('حُفظت تعليمات الدفع ورقم واتساب الإدارة. لم يُفعّل أي اشتراك بهذه العملية.');
  });
});
async function loadPrices() {
  const rows = await request('/rest/v1/fanbus_subscription_prices?select=plan,amount,currency', { method: 'GET', token: state.session.token });
  if (!Array.isArray(rows) || rows.length !== 2) throw new Error('INVALID_RESPONSE');
  const next = {};
  for (const row of rows) {
    if (!['monthly', 'annual'].includes(row.plan) || row.currency !== 'DZD') throw new Error('INVALID_RESPONSE');
    next[row.plan] = amount(row.amount);
  }
  state.prices = next;
  $('monthlyPrice').value = next.monthly ?? '';
  $('annualPrice').value = next.annual ?? '';
  updateActivationPrice();
}
function addPair(list, label, value) {
  list.append(element('dt', label), element('dd', value));
}
async function showPhoto(driver, target, control) {
  const encoded = storagePath(driver.bus_photo_path);
  const result = await request('/storage/v1/object/sign/fanbus-bus-photos/' + encoded, {
    body: { expiresIn: 120 }, token: state.session.token
  });
  const signed = result?.signedURL || result?.signedUrl;
  if (typeof signed !== 'string') throw new Error('INVALID_RESPONSE');
  const url = new URL(signed.startsWith('/object/') ? '/storage/v1' + signed : signed, base);
  if (url.origin !== new URL(base).origin || !url.pathname.startsWith('/storage/v1/object/sign/fanbus-bus-photos/')) throw new Error('INVALID_RESPONSE');
  const image = element('img', undefined, 'bus-photo');
  image.alt = 'صورة حافلة ' + driver.first_name + ' ' + driver.last_name;
  image.referrerPolicy = 'no-referrer';
  image.addEventListener('error', () => { target.replaceChildren(element('p', 'تعذّر تحميل الصورة. اضغط عرض الصورة للمحاولة من جديد.')); control.disabled = false; });
  image.src = url.href;
  target.replaceChildren(image);
  control.disabled = true;
}
function validatePage(data) {
  if (!data || !Array.isArray(data.rows) || !Number.isInteger(Number(data.total)) || Number(data.total) < 0 || data.pageSize !== 50) throw new Error('INVALID_RESPONSE');
}
async function loadDrivers() {
  const data = await rpc('fanbus_admin_drivers', { p_page: state.driverPage, p_status: $('statusFilter').value });
  validatePage(data);
  state.driverTotal = Number(data.total);
  $('driverCount').textContent = 'عدد التسجيلات المطابقة: ' + state.driverTotal;
  const fragment = document.createDocumentFragment();
  for (const driver of data.rows) {
    const card = element('article', undefined, 'driver');
    const fullName = driver.first_name + ' ' + driver.last_name;
    card.append(element('h2', fullName));
    const list = element('dl');
    addPair(list, 'التسجيل', statusLabels[driver.status] || 'غير معروف');
    addPair(list, 'الهاتف', driver.phone);
    addPair(list, 'واتساب', driver.whatsapp);
    addPair(list, 'سنة الصنع', String(driver.bus_year));
    addPair(list, 'الاشتراك', driver.subscription_active ? 'نشط (' + (planLabels[driver.subscription_plan] || '') + ')' : 'غير نشط');
    addPair(list, 'انتهاء المدة', dateText(driver.subscription_ends_at));
    if (driver.review_note) addPair(list, 'ملاحظة المراجعة', driver.review_note);
    card.append(list);
    const photo = element('div');
    const tools = element('div', undefined, 'toolbar');
    tools.append(button('عرض صورة الحافلة', control => showPhoto(driver, photo, control)));
    const review = async status => {
      const note = window.prompt('ملاحظة المراجعة (اختيارية):', '');
      if (note === null) return;
      if (note.length > 1000) throw new Error('INVALID_NOTE');
      if (!window.confirm((status === 'approved' ? 'قبول' : 'رفض') + ' تسجيل ' + fullName + '؟ تأكد من فحص صورة الحافلة وبياناتها.')) return;
      await rpc('fanbus_review_driver', { p_driver_id: driver.user_id, p_status: status, p_note: note });
      notice('حُفظ قرار مراجعة السائق.');
      await loadDrivers();
    };
    if (driver.status !== 'approved') tools.append(button('قبول التسجيل', () => review('approved')));
    if (driver.status !== 'rejected') tools.append(button('رفض التسجيل', () => review('rejected'), 'danger'));
    const activate = button('تفعيل اشتراك يدويًا', async () => {
      await loadPrices();
      state.selected = driver;
      state.requestId = crypto.randomUUID();
      $('activationDriver').textContent = fullName;
      $('activationPlan').value = 'monthly';
      $('paymentVerified').checked = false;
      $('paymentNote').value = '';
      updateActivationPrice();
      $('activationDialog').showModal();
    });
    activate.disabled = driver.status !== 'approved' || driver.subscription_active;
    tools.append(activate);
    card.append(tools, photo);
    fragment.append(card);
  }
  if (!data.rows.length) fragment.append(element('p', 'لا توجد تسجيلات في هذه القائمة. لن تظهر بيانات تجريبية على أنها تسجيلات فعلية.'));
  $('driverList').replaceChildren(fragment);
  $('driversPage').textContent = 'صفحة ' + (state.driverPage + 1);
  $('previousDrivers').disabled = state.driverPage === 0;
  $('nextDrivers').disabled = (state.driverPage + 1) * 50 >= state.driverTotal;
}
async function showBusLocation(tripId,target) {
  const rows = await request('/rest/v1/fanbus_live_locations?select=trip_id,sharing_id,is_sharing,latitude,longitude,captured_at&trip_id=eq.' + encodeURIComponent(tripId), {method:'GET',token:state.session.token});
  if (!Array.isArray(rows) || rows.length > 1) throw new Error('INVALID_RESPONSE');
  const row=rows[0]; target.replaceChildren();
  if (!row || !row.is_sharing) { target.append(element('p','مشاركة موقع الحافلة متوقفة أو لا توجد قراءة.')); return; }
  if (row.latitude === null || row.longitude === null) target.append(element('p','المشاركة مفعلة بالخادم، وبانتظار أول قراءة من السائق.'));
  else {
    if (!Number.isFinite(row.latitude) || !Number.isFinite(row.longitude)) throw new Error('INVALID_RESPONSE');
    target.append(element('p','آخر موقع مسجل: ' + row.latitude + ', ' + row.longitude),element('p','وقت قراءة جهاز السائق: ' + dateText(row.captured_at)));
  }
  target.append(element('p','هذه آخر قراءة محفوظة وليست دليلًا على اتصال حي مستمر.'),button('إيقاف مشاركة موقع هذه الرحلة',async()=>{
    if (!window.confirm('إيقاف مشاركة موقع هذه الرحلة؟')) return;
    await rpc('fanbus_stop_location',{p_trip_id:tripId,p_sharing_id:row.sharing_id});
    await showBusLocation(tripId,target);
  },'danger'));
}
async function loadTrips() {
  const data = await rpc('fanbus_admin_trips', { p_page: state.tripPage, p_status: $('tripStatusFilter').value });
  validatePage(data);
  state.tripTotal = Number(data.total);
  $('tripCount').textContent = 'عدد الرحلات المطابقة: ' + state.tripTotal;
  const fragment = document.createDocumentFragment();
  const labels = { pending: 'بانتظار الموافقة', open: 'الحجز مفتوح', full: 'اكتمل العدد', rejected: 'مرفوضة', closed: 'مغلقة', draft: 'مسودة' };
  for (const trip of data.rows) {
    if (typeof trip.id !== 'string' || !Number.isInteger(trip.seat_capacity) || !Number.isInteger(trip.booked_passengers)) throw new Error('INVALID_RESPONSE');
    const card = element('article', undefined, 'driver');
    card.append(element('h2', trip.origin + ' ← ' + trip.destination));
    const list = element('dl');
    addPair(list, 'السائق', trip.first_name + ' ' + trip.last_name);
    addPair(list, 'هاتف السائق', trip.driver_phone);
    addPair(list, 'الحالة', labels[trip.status] || 'غير معروفة');
    addPair(list, 'الانطلاق بتوقيت الجزائر', dateText(trip.departure_at));
    addPair(list, 'الحافلة', trip.bus_type + '، سنة ' + trip.bus_year);
    addPair(list, 'المقاعد المحجوزة / السعة', trip.booked_passengers + ' / ' + trip.seat_capacity);
    addPair(list, 'أجرة المناصر نقدًا', money(trip.fare));
    addPair(list, 'اشتراك السائق', trip.subscription_active ? 'نشط' : 'غير نشط');
    if (trip.review_note) addPair(list, 'ملاحظتك', trip.review_note);
    card.append(list);
    if (['open','full','closed'].includes(trip.status)) {
      const location=element('div');
      card.append(button('قراءة آخر موقع للحافلة',()=>showBusLocation(trip.id,location)),location);
    }
    if (trip.status === 'pending') {
      const controls = [];
      const review = async decision => {
        const note = window.prompt('ملاحظة مراجعة الرحلة (اختيارية):', '');
        if (note === null) return;
        if (note.length > 1000) throw new Error('INVALID_NOTE');
        if (!window.confirm(decision === 'approved' ? 'الموافقة على نشر هذه الرحلة بالسعر والمقاعد والموعد المبين؟' : 'رفض طلب نشر هذه الرحلة؟')) return;
        try {
          const saved = await rpc('fanbus_review_trip', { p_trip_id: trip.id, p_decision: decision, p_note: note.trim() });
          if (!saved || typeof saved.id !== 'string') throw new Error('INVALID_RESPONSE');
        } catch (error) {
          controls.forEach(control => { control.disabled = true; });
          throw error;
        }
        notice('حُفظ قرار مراجعة الرحلة.');
        await loadTrips();
      };
      controls.push(button('الموافقة والنشر', () => review('approved')),
        button('رفض الرحلة', () => review('rejected'), 'danger'));
      const tools = element('div', undefined, 'toolbar');
      tools.append(...controls); card.append(tools);
    }
    fragment.append(card);
  }
  if (!data.rows.length) fragment.append(element('p', 'لا توجد رحلات في هذه القائمة.'));
  $('tripList').replaceChildren(fragment);
  $('tripsPage').textContent = 'صفحة ' + (state.tripPage + 1);
  $('previousTrips').disabled = state.tripPage === 0;
  $('nextTrips').disabled = (state.tripPage + 1) * 50 >= state.tripTotal;
}
$('reloadTrips').addEventListener('click', () => run(loadTrips));
$('tripStatusFilter').addEventListener('change', () => run(async () => { state.tripPage = 0; await loadTrips(); }));
$('previousTrips').addEventListener('click', () => run(async () => { if (state.tripPage > 0) state.tripPage--; await loadTrips(); }));
$('nextTrips').addEventListener('click', () => run(async () => { if ((state.tripPage + 1) * 50 < state.tripTotal) state.tripPage++; await loadTrips(); }));
function updateActivationPrice() {
  const price = state.prices[$('activationPlan').value];
  $('activationAmount').textContent = 'السعر الحالي: ' + money(price);
  $('confirmActivation').disabled = amount(price) === null;
}
async function loadAudit() {
  const data = await rpc('fanbus_admin_audit_page', { p_page: state.auditPage });
  validatePage(data);
  state.auditTotal = Number(data.total);
  const fragment = document.createDocumentFragment();
  for (const row of data.rows) {
    const card = element('article', undefined, 'driver');
    card.append(element('h2', actionLabels[row.action] || row.action), element('p', dateText(row.created_at)));
    if (row.target_id) card.append(element('small', 'معرّف السجل: ' + row.target_id));
    card.append(element('pre', JSON.stringify(row.details, null, 2)));
    fragment.append(card);
  }
  if (!data.rows.length) fragment.append(element('p', 'لا توجد عمليات مسجلة.'));
  $('auditList').replaceChildren(fragment);
  $('auditPage').textContent = 'صفحة ' + (state.auditPage + 1);
  $('previousAudit').disabled = state.auditPage === 0;
  $('nextAudit').disabled = (state.auditPage + 1) * 50 >= state.auditTotal;
}
$('loginForm').addEventListener('submit', event => {
  event.preventDefault();
  const email = $('email').value.trim();
  const password = $('password').value;
  $('password').value = '';
  run(async () => {
    if (!validConfig(config)) throw new Error('REQUEST_FAILED');
    const data = await request('/auth/v1/token?grant_type=password', { body: { email, password } });
    if (!data?.access_token || !Number.isFinite(Number(data.expires_in)) || Number(data.expires_in) <= 0) throw new Error('INVALID_RESPONSE');
    state.session = { token: data.access_token, expiresAt: Date.now() + Number(data.expires_in) * 1000 };
    state.timer = setTimeout(() => { clearSession(); notice('انتهت الجلسة. سجّل الدخول من جديد.'); }, Math.min(Number(data.expires_in) * 1000, 2147483647));
    const admin = await rpc('fanbus_is_admin');
    if (admin !== true) {
      try { await request('/auth/v1/logout', { token: state.session.token }); } finally { clearSession(); }
      throw new Error('ADMIN_REQUIRED');
    }
    $('loginPanel').hidden = true;
    $('dashboard').hidden = false;
    $('logout').hidden = false;
    state.driverPage = 0; state.tripPage = 0;
    for (const name of ['drivers', 'trips', 'prices', 'audit']) $(name + 'Tab').hidden = name !== 'drivers';
    for (const item of document.querySelectorAll('[data-tab]')) item.setAttribute('aria-pressed', String(item.dataset.tab === 'drivers'));
    await loadPrices();
    await loadDrivers();
    notice('دخلت بحساب الإدارة المعتمد.');
  });
});
$('logout').addEventListener('click', () => run(async () => {
  try { if (state.session) await request('/auth/v1/logout', { token: state.session.token }); }
  finally { clearSession(); notice('مُسحت جلسة هذه الصفحة.'); }
}));
for (const tabButton of document.querySelectorAll('[data-tab]')) tabButton.addEventListener('click', () => run(async () => {
  const tab = tabButton.dataset.tab;
  for (const name of ['drivers', 'trips', 'prices', 'audit']) $(name + 'Tab').hidden = name !== tab;
  for (const item of document.querySelectorAll('[data-tab]')) item.setAttribute('aria-pressed', String(item === tabButton));
  if (tab === 'prices') { await loadPrices(); await loadPaymentSettings(); }
  if (tab === 'audit') await loadAudit();
  if (tab === 'trips') await loadTrips();
}));
$('reloadDrivers').addEventListener('click', () => run(loadDrivers));
$('statusFilter').addEventListener('change', () => run(async () => { state.driverPage = 0; await loadDrivers(); }));
$('previousDrivers').addEventListener('click', () => run(async () => { if (state.driverPage > 0) state.driverPage--; await loadDrivers(); }));
$('nextDrivers').addEventListener('click', () => run(async () => { if ((state.driverPage + 1) * 50 < state.driverTotal) state.driverPage++; await loadDrivers(); }));
$('previousAudit').addEventListener('click', () => run(async () => { if (state.auditPage > 0) state.auditPage--; await loadAudit(); }));
$('nextAudit').addEventListener('click', () => run(async () => { if ((state.auditPage + 1) * 50 < state.auditTotal) state.auditPage++; await loadAudit(); }));
$('pricesForm').addEventListener('submit', event => {
  event.preventDefault();
  run(async () => {
    const monthly = amount($('monthlyPrice').value);
    const annual = amount($('annualPrice').value);
    if (monthly === null || annual === null) throw new Error('INVALID_PRICE');
    if (!window.confirm('حفظ السعر الشهري ' + money(monthly) + ' والسنوي ' + money(annual) + '؟')) return;
    await rpc('fanbus_set_prices', { p_monthly: monthly, p_annual: annual });
    notice('حُفظت أسعار الاشتراك.');
    await loadPrices();
  });
});
$('activationPlan').addEventListener('change', updateActivationPrice);
$('cancelActivation').addEventListener('click', () => { if (!state.busy) $('activationDialog').close(); });
$('activationDialog').addEventListener('cancel', event => { if (state.busy) event.preventDefault(); });
$('activationForm').addEventListener('submit', event => {
  event.preventDefault();
  run(async () => {
    if (!state.selected || !state.requestId || !$('paymentVerified').checked) throw new Error('VERIFY_PAYMENT_FIRST');
    const plan = $('activationPlan').value;
    const price = amount(state.prices[plan]);
    if (price === null) throw new Error('PRICE_NOT_CONFIGURED');
    const id = await rpc('fanbus_activate_subscription', {
      p_driver_id: state.selected.user_id, p_plan: plan, p_expected_amount: price,
      p_payment_verified: true, p_request_id: state.requestId, p_payment_note: $('paymentNote').value.trim()
    });
    if (typeof id !== 'string') throw new Error('INVALID_RESPONSE');
    $('activationDialog').close();
    state.selected = null;
    state.requestId = null;
    notice('فُعّل الاشتراك يدويًا.');
    await loadDrivers();
  });
});
window.addEventListener('pagehide', clearSession);
if (!validConfig(config)) {
  notice('اللوحة غير مربوطة بالخادم بعد. أكمل إعداد Supabase والمفتاح العام وتعيين حساب الأدمن. الدخول مقفل حتى اكتمال الإعداد.', true);
  $('loginForm').querySelector('button').disabled = true;
}
