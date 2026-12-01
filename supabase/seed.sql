-- ============================================================
-- ACADEMIX Online — بيانات تجريبية (Seed)
-- 3 كورسات مساحة نموذجية بدروسها وأسعارها.
-- ⚠️ الفيديوهات هنا روابط تجريبية (Big Buck Bunny) — بدّلها من
-- لوحة الأدمن بلينكات فيديوهاتك الحقيقية، أو احذف الكورسات
-- التجريبية وضيف كورساتك من اللوحة.
-- نفّذ الملف ده في SQL Editor بعد schema.sql (اختياري).
-- ============================================================

-- ---------- إعدادات افتراضية ----------
insert into public.settings (key, value) values
  ('bundle_title', '"الشامل — كل الكورسات"'),
  ('bundle_price_egp', '700'),
  ('payment_method', '"instapay"'),
  ('payment_number', '"01xxxxxxxxx"'),
  ('payment_name', '"ACADEMIX"'),
  ('subscription_months', '1')
on conflict (key) do nothing;

-- ---------- الكورسات ----------
insert into public.courses (title, description, sort_order, is_active) values
  ('كورس الميزان', 'من الصفر للاحتراف في استخدام ميزان القامة: التركيب والضبط والقراءة وحساب المناسيب — شرح عملي خطوة بخطوة.', 1, true),
  ('كورس التوتال ستيشن', 'احتراف جهاز التوتال ستيشن: الضبط والربط والرفع المساحي والتوقيع على الطبيعة، مع تمارين عملية.', 2, true),
  ('كورس GPS / GNSS', 'أساسيات أجهزة GPS والـ GNSS في المساحة: الإحداثيات والرفع والتوقيع وتصحيح الأخطاء.', 3, true)
on conflict do nothing;

-- ---------- أسعار الكورسات (لوحدها) ----------
insert into public.course_prices (course_id, price_egp)
select id, price from (values
  ('كورس الميزان', 250),
  ('كورس التوتال ستيشن', 350),
  ('كورس GPS / GNSS', 300)
) as t(title, price)
join public.courses c on c.title = t.title
on conflict (course_id) do nothing;

-- ---------- دروس كورس الميزان ----------
insert into public.lessons (course_id, title, description, video_url, is_free, sort_order, duration_minutes)
select c.id, l.title, l.description, l.video_url, l.is_free, l.sort_order, l.duration_minutes
from public.courses c
cross join (values
  ('مقدمة عن الميزان وأنواعه', 'تعريف بجهاز الميزان وأجزائه واستخداماته في المساحة.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', true, 1, 12),
  ('تركيب الميزان وضبط الأفقية', 'خطوات تركيب الجهاز على الحامل وضبط الفقاعة.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 2, 15),
  ('القراءة على القامة', 'إزاي تقرأ الأرقام على القامة صح وتتجنب أخطاء القراءة.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 3, 14),
  ('حساب المناسيب والميزانية الطولية', 'حساب منسوب النقاط وعمل ميزانية طولية خطوة بخطوة.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 4, 18),
  ('تمرين عملي: ميزانية كاملة لموقع', 'تطبيق عملي شامل على موقع حقيقي من أول التركيب لحد الحساب.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 5, 20)
) as l(title, description, video_url, is_free, sort_order, duration_minutes)
where c.title = 'كورس الميزان'
  and not exists (select 1 from public.lessons x where x.course_id = c.id and x.title = l.title);

-- ---------- دروس كورس التوتال ستيشن ----------
insert into public.lessons (course_id, title, description, video_url, is_free, sort_order, duration_minutes)
select c.id, l.title, l.description, l.video_url, l.is_free, l.sort_order, l.duration_minutes
from public.courses c
cross join (values
  ('مقدمة عن التوتال ستيشن', 'تعريف بالجهاز وإمكانياته والفرق بينه وبين الميزان.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', true, 1, 10),
  ('ضبط الجهاز والربط على نقطة معلومة', 'التسامت والضبط وربط الجهاز بالإحداثيات.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 2, 16),
  ('الرفع المساحي بالتوتال ستيشن', 'رفع تفاصيل الموقع وحفظ النقاط.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 3, 17),
  ('التوقيع على الطبيعة', 'توقيع النقاط والإحداثيات على الأرض بدقة.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 4, 15),
  ('نقل البيانات وعمل المخطط', 'تفريغ البيانات من الجهاز وعمل مخطط مساحي.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 5, 13)
) as l(title, description, video_url, is_free, sort_order, duration_minutes)
where c.title = 'كورس التوتال ستيشن'
  and not exists (select 1 from public.lessons x where x.course_id = c.id and x.title = l.title);

-- ---------- دروس كورس GPS / GNSS ----------
insert into public.lessons (course_id, title, description, video_url, is_free, sort_order, duration_minutes)
select c.id, l.title, l.description, l.video_url, l.is_free, l.sort_order, l.duration_minutes
from public.courses c
cross join (values
  ('مقدمة عن GPS وGNSS', 'يعني إيه GNSS والفرق بين الأنظمة والأقمار.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', true, 1, 11),
  ('الإحداثيات وأنظمة المرجع', 'شرح الإحداثيات الجغرافية والمستوية وأنظمة الإسقاط.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 2, 14),
  ('الرفع بـ GPS', 'خطوات الرفع الميداني بجهاز GPS وطرق الرصد.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 3, 16),
  ('التوقيع وتصحيح الأخطاء', 'التوقيع بالـ GPS وأسباب الأخطاء وإزاي تصححها.', 'https://www.youtube.com/watch?v=aqz-KE-bpKQ', false, 4, 15)
) as l(title, description, video_url, is_free, sort_order, duration_minutes)
where c.title = 'كورس GPS / GNSS'
  and not exists (select 1 from public.lessons x where x.course_id = c.id and x.title = l.title);
