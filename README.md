<div align="center">

<img src="docs/banner.jpg" alt="تسميع — مصحف يسمعك ويصحّح لك" width="100%">

<br>

# تسميع · Tasmee

**مصحفٌ يسمع تلاوتك ويدلّك على الخطأ، بلا إنترنت.**<br>
تطبيق iOS أصلي يعمل بالكامل على الهاتف. صوتك لا يغادره، ولا حساب ولا إعلانات.

<br>

<a href="docs/video/itqan-demo.mp4">
  <img src="docs/video/itqan-demo.gif" alt="طالب يجرّب التطبيق: يقرأ فيظهر الخطأ تحت الكلمة ثم يشرح التطبيق سببه" width="720">
</a>

<sub>▶︎ اضغط على الصورة لمشاهدة الفيديو كاملًا بالصوت (٤٤ ثانية)</sub>

<br><br>

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-121110?style=flat-square&labelColor=121110&color=C9A24A)
![SwiftUI](https://img.shields.io/badge/SwiftUI-native-121110?style=flat-square&labelColor=121110&color=C9A24A)
![Offline](https://img.shields.io/badge/على%20الجهاز-بلا%20إنترنت-121110?style=flat-square&labelColor=121110&color=C9A24A)
![Riwayat](https://img.shields.io/badge/عرض%20٧%20روايات-121110?style=flat-square&labelColor=121110&color=C9A24A)

</div>

<div dir="rtl">

## الفكرة

كثيرون يحفظون القرآن ويراجعونه وحدهم، ولا يجدون من يسمعهم في كل وقت. **تسميع** يؤدّي دور المُسمِّع: تفتح المصحف عند الموضع الذي تحفظه، وتضغط الميكروفون، وتقرأ. فإذا أخطأت في حركة أو حرف أو كلمة، ظهر الخطأ تحت الكلمة نفسها، وقال لك التطبيق ما الذي قرأته وما الصواب.

وقاعدته الأولى: **لا يمرّر خطأً حقيقيًا، ولا يصحّح قارئًا مصيبًا.** وإذا لم يكن متأكدًا قال أقل.

## ماذا يكشف؟

| النوع | مثال |
|---|---|
| **حركة خاطئة** | «العين: قرأتها بفتحة، والصواب كسرة» |
| **حرف خاطئ أو ساقط** | حرف بُدِّل بآخر، أو همزة سقطت |
| **كلمة مكان كلمة** | «قرأتَ «يَوْمِ» مكان هذه الكلمة» |
| **كلمة تُركت** | «لم تُقرأ هذه الكلمة» |
| **آية تُركت** | «تخطّيت الآية ٣» |
| **أحكام التجويد** (اختياري) | المدّ والغنّة والقلقلة والإخفاء |

مستويان للتصحيح: **الأخطاء الواضحة** (الافتراضي)، و**مع أحكام التجويد** لمن يريد الدقة الكاملة.

## المميزات

<table dir="rtl">
<tr>
<td width="25%" align="center"><img src="docs/screens/reader.jpg" width="190"><br><b>الصفحة هي التطبيق</b><br><sub>المصحف أمامك وأنت تقرأ. تحت الكلمة الخاطئة خطّ أحمر، وفي الأسفل «خطآن · راجعها»</sub></td>
<td width="25%" align="center"><img src="docs/screens/detail.jpg" width="190"><br><b>يشرح الخطأ</b><br><sub>ما قرأته والصواب جنبًا إلى جنب، والحرف المقصود بلون مختلف، وسبب الخطأ بجملة</sub></td>
<td width="25%" align="center"><img src="docs/screens/summary.jpg" width="190"><br><b>ملخّص الجلسة</b><br><sub>كل خطأ بمكانه ونوعه. تضغط عليه فتعيد الآية</sub></td>
<td width="25%" align="center"><img src="docs/screens/listen.jpg" width="190"><br><b>استمع إلى الشيخ</b><br><sub>شريط تشغيل يتبع الكلمة التي تُتلى، مع تكرار الآية والمقطع</sub></td>
</tr>
<tr>
<td width="25%" align="center"><img src="docs/screens/listenopt.jpg" width="190"><br><b>خيارات الاستماع</b><br><sub>تكرار كل آية، ومن آية إلى آية، وتكرار المقطع، والسرعة، والانتقال للسورة التالية</sub></td>
<td width="25%" align="center"><img src="docs/screens/night.jpg" width="190"><br><b>مظهر ليلي</b><br><sub>أربعة مظاهر: تلقائي وأبيض وعاجي وليلي</sub></td>
<td width="25%" align="center"><img src="docs/screens/flow.jpg" width="190"><br><b>نص متدفّق</b><br><sub>بديل عن صفحات المصحف، وحجم الخط بيدك</sub></td>
<td width="25%" align="center"><img src="docs/screens/hide.jpg" width="190"><br><b>تسميع من الحفظ</b><br><sub>آيات باهتة أو مخفية تمامًا، فتقرأ من ذاكرتك</sub></td>
</tr>
<tr>
<td width="25%" align="center"><img src="docs/screens/warsh.jpg" width="190"><br><b>رواية ورش</b><br><sub>سبع روايات للعرض بخط مجمع الملك فهد</sub></td>
<td width="25%" align="center"><img src="docs/screens/index.jpg" width="190"><br><b>فهرس السور والأجزاء</b><br><sub>بحث سريع، وعلامة على السور التي فيها أخطاء</sub></td>
<td width="25%" align="center"><img src="docs/screens/settings.jpg" width="190"><br><b>كل شيء بيدك</b><br><sub>الرواية، وطريقة العرض، ومستوى التصحيح، والمظهر</sub></td>
<td></td>
</tr>
</table>

### وأكثر من ذلك

- **التسميع من الحفظ:** أخفِ الآيات (باهتة أو مخفية تمامًا) واقرأ من ذاكرتك، فيصحّح لك دون أن ترى النص.
- **استمع إلى الشيخ:** يقرأ لك الآية أو المقطع بصوت عبد الباسط (مرتّل ومجوّد) أو الحصري أو المنشاوي أو العفاسي. يتبع المصحف الكلمة التي تُتلى، ويكرّر الآية ١ أو ٢ أو ٣ أو ٥ أو ١٠ مرات أو بلا حدّ، ويدعم التحميل للاستماع بلا إنترنت (لرواية حفص).
- **قارن قراءتك بقراءة الشيخ:** في شاشة الخطأ زرّان: **قراءتك** (تسمع كلمتك بصوتك) و**الشيخ** (الكلمة نفسها بصوت الشيخ)، وتحتهما «اسمع الآية كاملة بصوت الشيخ». فتصحّح بأذنك، لا بقراءة النص فقط.
- **ملخّص الجلسة:** بعد التوقف تراجع كل ما أخطأت فيه، وتعيد الآية بضغطة.
- **تتبّع إذا أعدت القراءة:** إن رجعت وأعدت كلمةً أخطأت فيها وقرأتها صوابًا، زال الخطأ.
- **لمسة اهتزاز** عند الخطأ، و**VoiceOver** لكل عنصر، و**Dynamic Type** لنصوص الواجهة.
- **الخصوصية:** لا حساب ولا تتبّع. جلسات التسجيل تُحفظ على هاتفك فقط (آخر ٨ جلسات).

## كيف يعمل؟

```
الميكروفون ─▶ Log-Mel ─▶ شبكة Whisper-base (٢٠ م معامل)
                               │  تُنتج «النص الصوتي» الذي سُمع فعلًا
                               ▼
        النص الصوتي المتوقّع للآيات  ◀──  البحث عن الموضع (مكان القارئ)
                               │
                  محاذاة Levenshtein ثم قواعد الإمام
                               │
              رأي ثانٍ: «هل قيلت الكلمة فعلًا؟» (presence)
                               ▼
                     علامات تحت الكلمات في المصحف
```

- **كل شيء داخل التطبيق:** الشبكة، والقواعد الصوتية، والمصحف كاملًا بسبع روايات.
- **بلا مكتبات خارجية:** أُعيد بناء الشبكة بلغة Swift فوق Accelerate، وتحقّقنا من مطابقتها للنموذج الأصلي رقمًا برقم (argmax ١٠٠٪ على الإطارات المختبرة).
- **رأي ثانٍ:** التطبيق يحذف أي ملاحظة لا يطمئن إليها النموذج نفسه، فيقلّ الإنذار الكاذب.
- **التقدّم يتبع صوتك:** النافذة الحالية هي الصفحة التي تقرأ فيها، فإن انتقلت إلى سورة أخرى وجدك التطبيق.

## الأرقام

مقاسة على تسجيلات حقيقية، لا على وعود:

| المقياس | القيمة |
|---|---|
| تنبيه خاطئ على كلمات **١٨ قارئًا محترفًا** (تسجيلات استوديو) | **١٫٤٪** من الكلمات |
| تنبيه خاطئ على **١٥٩ تسجيلًا منزليًّا** لمتعلّمين | **٣٫٩٪** من الكلمات |
| زمن فحص الآية الواحدة (Apple M4) | **≈ ٣٥ م.ث** |
| زمن الفحص على iPhone 14 Pro Max | **≈ ١١٠ م.ث لكل ١٠ ثوانٍ** من الصوت |
| حجم التطبيق | **٥٦ م.ب** (الأوزان fp16 بحجم ٤١ م.ب) |

محاكاة الأخطاء المتعمّدة: ٧ من ٧ في الاختبار الأول، و١٠ من ١١ في اختبار إسقاط الكلمات من وسط الآية، و٠ تنبيه خاطئ على ٣٩ آية لقرّاء محترفين.

## حدود نعرفها

نكتب هذا لأن الصدق مع القارئ جزء من الفكرة:

- **التصحيح** يعمل لروايتَي **حفص وورش** فقط. أما **العرض** فبالروايات السبع.
- في مستوى «الأخطاء الواضحة» قد لا يلتقط التطبيق تبديل حرف واحد داخل الكلمة، لأن النموذج يخطئ سماع بعض الحروف في أصوات المتعلّمين. مستوى التجويد أحدّ لكنه أكثر تنبيهًا.
- إسقاط الكلمة قبل الأخيرة في آية قصيرة جدًّا (مثل «غاسق» في الفلق ٣) تُقرأ أحيانًا «كلمة مختلفة» لا «كلمة متروكة».
- ست آيات في رواية ورش لا يدعمها المصحّح بعد.
- التطبيق **مساعد** للمراجعة وليس بديلًا عن شيخ يسمع منك ويجيزك.
- iOS فقط حاليًا. لم يُنشر على App Store بعد.

## تشغيل المشروع

يحتاج Xcode حديثًا (جُرّب على 26.6) و iOS 17 فما فوق.

```bash
git clone https://github.com/ahmed-del11/itqan.git
cd itqan/app/Tasmee
open Tasmee.xcodeproj
```

اختر محاكي iPhone أو هاتفك ثم **Run**. لا حاجة لـ CocoaPods ولا لحزم خارجية. بيانات المصحف والنموذج موجودة في `app/Tasmee/Data`.

اختبارات المحرّك:

```bash
cd app/TasmeeEngine && swift test
```

> بعض الاختبارات تستعمل تسجيلات صوتية شخصية لم تُنشر في المستودع، فتحتاج إلى مقاطعك الخاصة في `app/Tasmee/Data/demo/`.

للتجربة في المحاكي بلا ميكروفون يقبل التطبيق وسائط تشغيل مثل `-demo <ملف.wav> -demoPage <صفحة>` و`-theme night` و`-riwayah warsh`. التفاصيل في [`app/PROGRESS.md`](app/PROGRESS.md).

## هيكل المستودع

```
app/
  Tasmee/          تطبيق SwiftUI (الواجهة، المصحف، التسجيل، الاستماع)
  TasmeeEngine/    محرّك الفحص بلغة Swift (Mel، الشبكة، Levenshtein، القواعد) واختباراته
  tools/           سكربتات Python التي تبني قاعدة البيانات الصوتية والمصحف والأوزان
  PRODUCT.md       لمن التطبيق ولماذا
  DESIGN.md        نظام التصميم «الكسوة والحزام»
  PROGRESS.md      سجلّ البناء والقرارات والقياسات
prototype/         النموذج الأولي بـ Python والمقاييس (bench / eval)
docs/              الصور والفيديو الذي تراه أعلاه
```

## التصميم

الصفحة هي الشاشة، والكسوة السوداء إطارها، وخيط ذهبي واحد (الحزام) يحمل الشيء النشط الوحيد: اسم السورة والميكروفون وشريط التلاوة. والعلامات تُخاط تحت الكلمات: **خطّ أحمر ونقطة** للخطأ، و**منقّط عنبري** للتلميح. فمن لا يميّز الألوان يقرأ الفرق من الشكل. القصة كاملة في [`app/DESIGN.md`](app/DESIGN.md).

## الشكر والمصادر

- **النموذج:** [HisnLabs/tajweed-v2](https://huggingface.co/HisnLabs/tajweed-v2) (Apache-2.0)، ويشير في ملفاته إلى نموذج `obadx/muaalem-model-v3_2`. قواعد الإمام مأخوذة منه، وأُعيد تنفيذ الشبكة والواجهة الصوتية بـ Swift.
- **نصوص المصحف وخطوطه وصفحاته** للروايات السبع: [quran-ws/quran-text](https://github.com/quran-ws) بترخيص CC BY 4.0، عن مجمع الملك فهد لطباعة المصحف الشريف. انظر [`QURAN_TEXT_LICENSE.txt`](app/Tasmee/Data/QURAN_TEXT_LICENSE.txt).
- **النص الصوتي المتوقّع** بُني بمكتبة `quran-transcript`.
- **تسجيلات الشيوخ** للاستماع من [quran.com](https://quran.com) (تُبَثّ ولا تُضمَّن في التطبيق).
- مجموعات تقييم المتعلّمين: QDAT و IqraEval. ومقطع الصوت في الفيديو لمتعلّم من هذه المجموعات.

نسأل الله أن ينفع به، وأن يجعله خالصًا لوجهه الكريم.

</div>

---

<div align="center">

## English

</div>

**Tasmee (تسميع)** is a native iOS (SwiftUI, iOS 17+) Quran recitation checker that works **fully offline**. Open the mushaf, tap the mic, recite. It marks real mistakes right under the word: wrong haraka, wrong or missing letters, a swapped word, a skipped word or ayah. Each mark says what you read and what was expected. Optional tajweed mode adds madd, ghunnah, qalqalah and ikhfa.

- **On-device only:** a Whisper-base encoder with a CTC head (20M params) re-implemented in Swift on Accelerate, a precomputed expected phonetic script, Levenshtein alignment, rule engine, and a second-opinion "presence" check that drops remarks the model itself is unsure of. No account, no network, no ads.
- **The mushaf is the interface:** 7 riwayat for display (Hafs, Warsh, Qalun, Duri, Susi, Shu'bah, Bazzi) in King Fahd Complex script, page or flowing layout, four themes, hide-the-text memorisation mode, listen-to-the-sheikh with repeat and offline download.
- **Measured:** 1.4% false alarms on 18 professional reciters, 3.9% on 159 home-recorded learners, about 35 ms per ayah on an M4, 56 MB app bundle.
- **Limits:** checking supports Hafs and Warsh only (display covers seven); single-letter swaps can slip past the default level; it is a study aid, not a replacement for a teacher; iOS only for now.

Build it: open `app/Tasmee/Tasmee.xcodeproj` in Xcode and run. No third-party dependencies. See [`app/PROGRESS.md`](app/PROGRESS.md) for the full engineering log.

<sub>Quran text and fonts: quran-ws / King Fahd Complex, CC BY 4.0. Model: HisnLabs/tajweed-v2, Apache-2.0.</sub>
