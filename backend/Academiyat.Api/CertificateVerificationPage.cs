namespace Academiyat.Api;

public static class CertificateVerificationPage
{
    public const string Html = """
<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="theme-color" content="#14213d">
  <title>التحقق من الشهادة | أكاديميات</title>
  <style>
    :root { color-scheme: light; font-family: system-ui, sans-serif; background: #f3f6fb; color: #14213d; }
    body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px; box-sizing: border-box; }
    main { width: min(100%, 620px); background: white; border: 1px solid #dce4ef; border-radius: 20px; padding: 32px; box-sizing: border-box; box-shadow: 0 12px 36px #14213d12; }
    h1 { margin-top: 0; font-size: 1.7rem; }
    #status { padding: 14px 16px; border-radius: 12px; background: #eef2f8; line-height: 1.8; }
    #status.valid { background: #e8f6ee; color: #17633a; }
    #status.invalid { background: #fff0ed; color: #9a2d20; }
    dl { display: grid; grid-template-columns: minmax(110px, 150px) 1fr; gap: 12px; margin: 24px 0 0; }
    dt { color: #5c6b80; } dd { margin: 0; overflow-wrap: anywhere; font-weight: 600; }
    .muted { color: #66758a; font-size: .9rem; margin-top: 24px; }
  </style>
</head>
<body>
  <main>
    <h1>التحقق من الشهادة</h1>
    <p id="status" role="status" aria-live="polite">جارٍ التحقق من بيانات الشهادة…</p>
    <dl id="details" hidden>
      <dt>رقم الشهادة</dt><dd id="number"></dd>
      <dt>الأكاديمية</dt><dd id="academy"></dd>
      <dt>الدورة</dt><dd id="course"></dd>
      <dt>عدد الدروس</dt><dd id="lessons"></dd>
      <dt>تاريخ الإصدار</dt><dd id="issued"></dd>
      <dt>الحالة</dt><dd id="certificate-status"></dd>
    </dl>
    <p class="muted">هذه الصفحة تتحقق من سجل الشهادة لدى منصة أكاديميات، ولا تعرض بيانات صاحب الشهادة الشخصية.</p>
  </main>
  <script>
    (() => {
      const status = document.getElementById('status');
      const details = document.getElementById('details');
      const params = new URLSearchParams(window.location.search);
      const code = (params.get('code') || '').trim();
      let api;
      try {
        api = new URL(params.get('api') || window.location.origin, window.location.origin);
        if (!['http:', 'https:'].includes(api.protocol) || api.username || api.password) {
          throw new Error('invalid api url');
        }
      } catch (_) {
        status.textContent = 'رابط خدمة التحقق غير صالح.';
        status.className = 'invalid';
        return;
      }
      if (!code) {
        status.textContent = 'أدخل رقم شهادة صالحاً عبر رابط التحقق.';
        status.className = 'invalid';
        return;
      }
      const setText = (id, value) => {
        document.getElementById(id).textContent = value == null || value === '' ? '—' : String(value);
      };
      fetch(new URL('/api/v1/certificates/' + encodeURIComponent(code) + '/verify', api), {
        headers: { 'Accept': 'application/json' }
      }).then(async response => {
        const data = await response.json().catch(() => ({}));
        if (!response.ok || data.valid !== true) {
          throw new Error(data.code === 'certificate_not_found'
            ? 'لم يتم العثور على شهادة بهذا الرقم.'
            : data.status === 'revoked' ? 'هذه الشهادة ملغاة.' : 'تعذر إثبات صلاحية هذه الشهادة.');
        }
        setText('number', data.certificateNumber);
        setText('academy', data.academyId);
        setText('course', data.courseId);
        setText('lessons', data.lessonCount);
        setText('issued', data.issuedAt ? new Date(data.issuedAt).toLocaleString('ar') : '—');
        setText('certificate-status', 'صالحة ومعتمدة');
        details.hidden = false;
        status.textContent = 'الشهادة صالحة ومسجلة في منصة أكاديميات.';
        status.className = 'valid';
      }).catch(error => {
        status.textContent = error.message || 'تعذر الاتصال بخدمة التحقق.';
        status.className = 'invalid';
      });
    })();
  </script>
</body>
</html>
""";
}
