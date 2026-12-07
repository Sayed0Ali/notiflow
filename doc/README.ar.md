# notiflow: بداية سريعة

`notiflow` باكدج إشعارات لأي تطبيق Flutter. بيشتغل فوق الباكدجات الرسمية
`firebase_messaging` و`flutter_local_notifications`، وبيضيف عليهم:

- سياسة واحدة للإشعارات والتطبيق مفتوح (`show` / `inApp` / `silent`).
- فتح الشاشة الصح لما المستخدم يدوس على إشعار، بس لما التطبيق يبقى جاهز.
- تسجيل الجهاز في الباك إند مع إعادة المحاولة.
- وضع الخصوصية (Discreet).
- تذكيرات محلية.

التفاصيل كلها بالإنجليزي في [الدليل الكامل](guide.md).

## 1. التثبيت

```yaml
dependencies:
  notiflow: ^0.2.1          # أو من git: ref v0.2.1
  firebase_core: ^5.2.0
```

## 2. Firebase

```sh
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --platforms=android,ios
```

الأمر ده بيحط `google-services.json` في `android/app/` و`GoogleService-Info.plist`
في `ios/Runner/`.

عشان الإشعارات تشتغل على iOS، ارفع مفتاح APNs (ملف .p8) في Firebase:
Project settings ← Cloud Messaging.

## 3. أندرويد (الخلاصة)

- `compileSdk = 37`، و`minSdk` على الأقل 24، وفعّل desugaring:
  `isCoreLibraryDesugaringEnabled = true` و`desugar_jdk_libs:2.1.4`.
- AGP 9.1.1 وplugin `com.google.gms.google-services`.
- الصلاحيات: `POST_NOTIFICATIONS` و`RECEIVE_BOOT_COMPLETED`.
- الـ meta-data:
  - `firebase_messaging_installation_id_enabled=true`
  - `firebase_messaging_auto_init_enabled=false`
  - `firebase_analytics_collection_enabled=false`
  - القناة الافتراضية `default_notification_channel_id`
  - الأيقونة `default_notification_icon`
- الـ receivers بتوع flutter_local_notifications التلاتة.
- أيقونة `ic_stat_notify`: بيضاء على خلفية شفافة، ومعاها `keep.xml`.

النسخ الكامل للملفات موجود في [الدليل الكامل](guide.md#android-setup).

## 4. iOS (محتاج Mac)

- فعّل Push Notifications و Background Modes (Remote notifications +
  Background fetch).
- ضيف في `Info.plist`:
  `FirebaseMessagingInstallationIdEnabled = YES` و
  `FirebaseMessagingAutoInitEnabled = NO`.
- في `AppDelegate.swift`، جوه `didFinishLaunchingWithOptions`:
  `FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()`.
- عشان الصور تظهر في الإشعار، ضيف Notification Service Extension.

## 5. التشغيل

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();          // الأول
  await Notiflow.instance.init(     // قبل runApp
    config: myConfig,
    router: MyRouter(),          // بيفتح الشاشة لما المستخدم يدوس على إشعار
    registrar: MyRegistrar(),    // بيكلم الباك إند (اختياري)
    observer: MyLogger(),        // لوج وأحداث (اختياري)
    locale: 'ar',
  );
  runApp(const MyApp());
}
```

## 6. الربط مع تطبيقك

```dart
final notiflow = Notiflow.instance;
await notiflow.setRoutingReady(ready: true);   // بعد الـ splash والجلسة والقفل
await notiflow.attachUser(userId);             // بعد تسجيل الدخول
await notiflow.detachUser();                   // بعد الخروج أو كزائر
await notiflow.updateDevice(locale: 'en');     // لما اللغة تتغير
await notiflow.updateDevice(discreet: true);   // وضع الخصوصية
await notiflow.subscribe('lang_ar');           // topic
await notiflow.requestPermission();            // في لحظة مناسبة، مش أول ما التطبيق يفتح
```

## 7. شكل الرسالة (payload v1)

المفاتيح دي بتتحط في `data`، وكل القيم نصوص.

| المفتاح | المعنى |
| --- | --- |
| `v` | إصدار الـ schema، وقيمته `"1"` |
| `id` | رقم الرسالة الفريد |
| `type` | نوع الرسالة، زي `reminder.checkin` |
| `route` | المسار اللي يتفتح لما المستخدم يدوس |

فيه كمان مفاتيح اختيارية: `params` و`channel` و`priority` و`privacy`
و`title` و`body` و`image` و`group` و`collapse` و`expiresAt`.

## 8. الإشعار مش بيظهر؟

راجع قسم [Troubleshooting](guide.md#troubleshooting) بالترتيب. أهم النقط:

- الصلاحية.
- الـ Installation ID اتسجّل؟
- السيرفر بيبعت بـ `fid` من firebase-admin 14.1 أو أحدث؟
- السيرفر بيمسح الأجهزة الميتة على كود
  `messaging/installation-id-not-registered`؟ الكود القديم
  `registration-token-not-registered` مش بيرجع مع `fid`.

## 9. جاي من FCM tokens؟

`getToken` و`onTokenRefresh` بقوا deprecated في firebase_messaging 17.
دليل النقل خطوة بخطوة (السيرفر الأول، وإزاي تمنع الإشعار المكرر، و
`init(legacyToken:)`): [migrating-from-tokens.md](migrating-from-tokens.md).
- سياسة الـ foreground للنوع ده.
- `expiresAt` و`privacy: secret`.
- الأيقونة.
- Force stop وموفّر البطارية.

## 10. إشعارات الشات والرد

- `stylesByType: {'chat': KitStyle.messaging}`: رسايل المحادثة الواحدة
  بتتجمع في إشعار واحد فيه اسم المرسل وآخر الرسايل. السيرفر بيبعتها
  data-only على Android، ومعاها `sender` و`conversation`.
- `KitAction.reply(...)`: زرار رد من غير ما التطبيق يتفتح، والنص بيوصل في
  `tap.input`.
- `init(backgroundHandler: myTopLevelFn)`: بيبعت الرد للسيرفر في الخلفية
  على طول.

## 11. أدوات

- `dart run notiflow:doctor`: بيفحص إعدادات Android وiOS ويقولك الحل.
- `package:notiflow/testing.dart`: اختبر الـ router والـ registrar بتوعك من
  غير Firebase ومن غير موبايل.
- [`notiflow-server`](../server/node/): باكيدج Node للسيرفر. بتبني الرسالة
  بلغة كل جهاز، وبتبعت على دفعات، وبتقولك على الأجهزة الميتة.
