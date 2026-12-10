/// Arabic-only strings for Local AI Assistant.
class S {
  static const appName = 'بسيط';
  static const home = 'الرئيسية';
  static const chat = 'المحادثة';
  static const conversations = 'المحادثات';
  static const newChat = 'محادثة جديدة';
  static const settings = 'الإعدادات';
  static const history = 'المحادثات السابقة';
  static const recentConversations = 'أحدث المحادثات';
  static const viewAll = 'عرض الكل';
  static const deleteChat = 'حذف المحادثة';
  static const deleteAll = 'حذف جميع المحادثات';
  static const typeMessage = 'اكتب رسالتك هنا...';
  static const send = 'إرسال';
  static const noModel = 'لا يوجد نموذج نشط';
  static const activeModel = 'النموذج النشط';
  static const emptyChat = 'ابدأ محادثة جديدة الآن';
  static const emptyChatDesc = 'اطرح سؤالاً، أو اطلب تلخيصاً، أو استفسر عن أي موضوع تريده باللغة العربية.';
  static const installedModels = 'النماذج المثبتة';
  static const downloadModel = 'تنزيل نموذج';
  static const importGguf = 'استيراد ملف GGUF من الهاتف';
  static const contextLength = 'طول السياق';
  static const temperature = 'درجة الحرارة (الإبداعية)';
  static const stopGeneration = 'إيقاف التوليد';
  static const generating = 'جارٍ توليد الرد...';
  static const interruptedMark = '(تم إيقاف الرد)';
  static const pause = 'إيقاف مؤقت';
  static const resume = 'استئناف';
  static const cancel = 'إلغاء';
  static const delete = 'حذف';
  static const confirmDeleteModel = 'حذف هذا النموذج من الجهاز؟';
  static const yes = 'نعم';
  static const no = 'لا';
  static const downloadUnavailable = 'التنزيل المباشر غير متاح حالياً لهذا النموذج: يتطلب تصريح Hugging Face أو استيراد ملف GGUF محلياً.';
  static const noInstalledModels = 'لا توجد نماذج مثبتة بعد';
  static const importing = 'جارٍ الاستيراد والتحقق من الملف...';
  static const imported = 'تم استيراد النموذج والتحقق من صلاحيته بنجاح';
  static const notImplemented = 'ستتوفر هذه الميزة في مرحلة لاحقة';

  // v0.4.7 core stability & model state strings
  static const noModelBannerTitle = 'لا يوجد نموذج نشط';
  static const noModelBannerDesc = 'لم تقم بتثبيت أو تفعيل أي نموذج بعد. يرجى اختيار نموذج من الكتالوج المعتمد أو استيراد ملف GGUF للبدء.';
  static const noModelShortNotice = 'يجب تفعيل نموذج للتمكن من إرسال الرسائل.';
  static const goToImportModel = 'إدارة النماذج والكتالوج';
  static const modelLoadingMessage = 'جارٍ تحميل النموذج إلى الذاكرة...';
  static const inputDisabledNoModel = 'يرجى تفعيل نموذج أولاً للبدء بالكتابة...';
  static const confirmDeleteChatTitle = 'تأكيد حذف المحادثة';
  static const confirmDeleteChatBody = 'هل أنت متأكد من حذف هذه المحادثة نهائياً؟ لا يمكن استرجاع الرسائل بعد حذفها.';
  static const confirmDeleteAllTitle = 'تأكيد حذف جميع المحادثات';
  static const confirmDeleteAllBody = 'هل أنت متأكد من مسح جميع المحادثات السابقة؟ هذا الإجراء نهائي ولا يمكن التراجع عنه.';
  static const cannotDeleteWhileGenerating = 'لا يمكن حذف المحادثات أثناء توليد الرد.';
  static const defaultConversationTitle = 'محادثة جديدة';

  // v0.4.8 model management & states
  static const modelCatalogTitle = 'كتالوج النماذج المعتمدة (الإصدار الأول)';
  static const statusNoModel = 'لا يوجد نموذج';
  static const statusDownloading = 'جارٍ التنزيل';
  static const statusDownloadPaused = 'التنزيل متوقف مؤقتاً';
  static const statusDownloaded = 'تم التنزيل';
  static const statusVerifying = 'جارٍ التحقق من بصمة SHA-256';
  static const statusVerified = 'تم التحقق بنجاح';
  static const statusLoading = 'جارٍ التحميل إلى الذاكرة';
  static const statusReady = 'جاهز للاستخدام';
  static const statusGenerating = 'جارٍ توليد الرد';
  static const statusUnloading = 'جارٍ تفريغ النموذج السابق وتحرير الذاكرة';
  static const statusError = 'خطأ في النموذج';
  static const statusIncompatible = 'النموذج غير متوافق مع المحرك';
  static const gatedNotice = 'نموذج مقيّد: يتطلب موافقة Hugging Face؛ يمكنك استيراد ملف GGUF يدوياً من مساحة الهاتف.';
  static const switchingModel = 'جارٍ تبديل النموذج بأمان وتحرير موارد النموذج السابق...';
  static const minRamNotice = 'الحد الأدنى للذاكرة:';
  static const recommendedRamNotice = 'الموصى به:';
  static const unverifiedChecksum = 'فشل التحقق: بصمة SHA-256 غير مطابقة للملف الأصلي.';
  static const memoryDeniedWarning = 'الذاكرة المتاحة غير كافية لتشغيل هذا النموذج بأمان.';

  // v0.4.9 UI/UX additions
  static const localAiBadge = 'يعمل محلياً 100%';
  static const offlineDesc = 'توليد ذكي فوري بدون إنترنت، وخصوصية تامة تحفظ كل البيانات على هاتفك.';
  static const startNewChatAction = 'بدء محادثة جديدة';
  static const noRecentConversations = 'لا توجد محادثات سابقة حتى الآن.';
  static const noConversationsFound = 'لم يتم العثور على محادثات تطابق بحثك.';
  static const searchConversations = 'البحث في المحادثات...';
  static const copyText = 'نسخ النص';
  static const copiedToClipboard = 'تم نسخ النص إلى الحافظة';
  static const assistantRole = 'المساعد الذكي';
  static const userRole = 'أنت';
  static const memoryStatus = 'حالة الذاكرة والنظام';
  static const deviceTotalRam = 'إجمالي ذاكرة الجهاز:';
  static const deviceAvailRam = 'الذاكرة المتاحة حالياً:';
  static const systemSafetyReserve = 'هامش أمان النظام:';
  static const inferenceEngine = 'محرك الاستدلال (llama.cpp)';
  static const manageModels = 'إدارة النماذج';
  static const modelReadyBadge = 'جاهز';
  static const modelLoadingBadge = 'جارٍ التحميل';
  static const modelUnloadedBadge = 'غير محمّل';
  static const modelErrorBadge = 'خطأ';
  static const cannotSendNotice = 'لا يمكن إرسال الرسالة: النموذج غير جاهز أو قيد التحميل.';
  static const suggestionsTitle = 'اقتراحات للبدء:';
  static const suggestion1 = 'اكتب لي ملخصاً موجزاً باللغة العربية';
  static const suggestion2 = 'اشرح لي مفهوم الذكاء الاصطناعي المحلي ببساطة';
  static const suggestion3 = 'قدم لي نصائح عملية لتنظيم الوقت والمهام';

  // v0.4.10 Identity & About Developer
  static const aboutSectionTitle = 'حول التطبيق';
  static const appVersionName = 'الإصدار v0.4.10';
  static const aboutAppDescription =
      'بسيط — مساعد ذكاء اصطناعي يعمل محلياً على جهازك.\n\nتم بناء وتطوير هذا التطبيق من قبل الباحث الأمني رفيق مجلي.';
  // Android back navigation
  // Settings lock during generation
  static const settingsLockedWhileGenerating =
      'جارٍ توليد رد الآن؛ إدارة النماذج والإعدادات معطلة مؤقتاً حتى ينتهي التوليد أو توقفه.';
  static const pressBackAgainToExit = 'اضغط مرة أخرى للخروج من التطبيق';

  static const developerCredit =
      'تم بناء وتطوير هذا التطبيق من قبل الباحث الأمني رفيق مجلي.';

  // Basit Search (On-Demand)
  static const webSearch = 'البحث عبر الإنترنت';
  static const webSearchToggleOn = 'البحث في ويكيبيديا العربية مفعّل لهذه الرسالة فقط';
  static const webSearchToggleOff = 'تفعيل البحث في ويكيبيديا العربية لهذه الرسالة';
  static const webSearchSettingTitle = 'السماح بالبحث الخارجي';
  static const webSearchSettingDesc = 'عند الإيقاف يختفي زر 🌐 ولا يُجرى أي اتصال بحث. التوليد يبقى محلياً دائماً.';
  static const webSearchArmedHint = '🌐 سيُبحث في ويكيبيديا العربية عن هذه الرسالة فقط';
  static const searchAnalyzing = 'جارٍ استخراج كلمات البحث محلياً...';
  static const searchAwaitingConfirm = 'بانتظار تأكيدك قبل إرسال كلمات البحث...';
  static const searchAnswering = 'جارٍ صياغة الإجابة محلياً من المصادر...';
  static const searchContextTooSmall = 'لا يتسع السياق الحالي للمقتطفات';
  static const searchNoQuery = 'تعذّر استخراج كلمات بحث من السؤال';
  static const searchNoticeTitle = 'قبل أول بحث خارجي';
  static const searchNoticeBody =
      'عند تفعيل 🌐 يستخرج النموذج المحلي كلمات بحث قصيرة من سؤالك الحالي، ثم تُرسل هذه الكلمات فقط إلى ويكيبيديا العربية. '
      'سيصل إلى ويكيبيديا أيضاً عنوان IP الخاص بك ووقت الطلب واسم التطبيق.\n\n'
      'لا تُرسل المحادثة أو سجلها أو ملفاتك، وتبقى صياغة الإجابة على جهازك. يمكنك إيقاف البحث الخارجي من الإعدادات.';
  static const searchNoticeAccept = 'موافق، تابِع';
  static const searchReviewTitle = 'راجع كلمات البحث قبل إرسالها';
  static const searchReviewBodyPrefix = 'لن يُرسل إلا هذا النص، ويمكنك تعديله قبل إرساله إلى';
  static const searchReviewLimitNote =
      'يحذف التطبيق البريد والروابط والأرقام الطويلة تلقائياً، لكنه لا يستطيع اكتشاف كل معلومة شخصية؛ احذف أي اسم أو تفصيل خاص.';
  static const searchSendAnyway = 'إرسال';
  static const searchKeepLocal = 'إجابة محلية فقط';
  static const sources = 'المصادر';
  static const usedExternalSearch = 'استُخدم بحث خارجي';
  static const sourceRevision = 'النسخة المستخدمة:';
  static const sourceAuthors = 'المؤلفون (سجل الصفحة):';
  static const sourcesModifiedNotice =
      'إعادة صياغة آلية: صاغ نموذج محلي هذه الإجابة من مقتطفات مختصرة من المصادر أعلاه، '
      'فهي معدّلة عن الأصل وقد تحتوي أخطاء، وليست نصاً منقولاً من المصدر ولا تمثّل مؤلفيه.';
  static const clearSearchCache = 'مسح نتائج البحث المؤقتة';
  static const searchCacheCleared = 'مُسحت نتائج البحث المؤقتة من الذاكرة';

  // BYOK
  static const byokTitle = 'مفاتيح مزودي البحث (BYOK)';
  static const byokUnavailable = 'غير متاح حالياً';
  static const byokNoneEligible =
      'هذه الميزة غير متاحة حالياً: دعم مزودي البحث الخارجيين بمفتاح شخصي قيد الدراسة. '
      'لا يمكن الآن إدخال مفتاح أو حفظه أو استخدامه، ولا يُرسل التطبيق أي مفتاح. '
      'لن يُضاف مزود إلا بعد مراجعة أمانه وشروط استخدامه وتكلفته ودعمه لتطبيقات الهاتف.';
  static const byokWikipediaNoKey =
      'البحث الحالي في ويكيبيديا العربية لا يحتاج إلى أي مفتاح.';
  static const byokDeferred = 'مؤجَّل';
  static const byokKeyHint = 'الصق مفتاح API الخاص بك';
  static const byokSave = 'حفظ المفتاح';
  static const byokDelete = 'حذف المفتاح';
  static const byokTest = 'اختبار الاتصال';
  static const byokEnable = 'تفعيل هذا المزود';
  static const byokSaved = 'حُفظ المفتاح بأمان على هذا الجهاز';
  static const byokDeleted = 'حُذف المفتاح';
  static const byokSavedTail = 'مفتاح محفوظ ينتهي بـ';
  static const byokTerms = 'شروط المزود';
  static const byokLocalWarning =
      'يُحفظ المفتاح مشفّراً في مخزن أندرويد الآمن ولا يُعرض بعد الحفظ، لكن ذلك لا يمنع مستخدماً متمكناً أو جهازاً مروّتاً من استخراجه أثناء الاستخدام.';
  static const byokTestConfirmTitle = 'اختبار الاتصال بالمزود';
  static const byokTestConfirmBody = 'سيُرسل طلب تجريبي واحد إلى المزود باستخدام مفتاحك، وقد يُحتسب من حصتك.';
  static const byokTestOk = 'نجح الاتصال بالمزود';
  static const byokTestFailed = 'تعذّر الاتصال بالمزود بهذا المفتاح';
}
