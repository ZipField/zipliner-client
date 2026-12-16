import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 岩缝爬升速度数值：< 0.02 m/s 保留 4 位小数（0.0025 这类慢速在 3 位下
/// 会被舍入丢精度），其余 3 位。readout/汇总/图表悬浮读数共用——同一速度
/// 在任何位置显示同一精度。
String seamSpeedText(double value) =>
    value.toStringAsFixed(value < 0.02 ? 4 : 3);

/// 应用自己的全部用户可见文案（按钮、状态、提示、错误说明等）。
///
/// 内置英文 [AppStringsEn] 和简体中文 [AppStringsZh]，跟随 `tf.locale`
/// 偏好自动切换。修改措辞或新增语言时，继承其中一个并覆盖需要的字段。
///
/// 在控件里使用：`AppStrings.of(context).cancel`；
/// 在没有 `BuildContext` 的服务里使用由 [AppServices] 注入的实例。
abstract class AppStrings {
  const AppStrings();

  /// 当前语言的文案；找不到时返回英文。
  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ?? const AppStringsEn();

  // ---- 通用 ----
  String get cancel;
  String get save;
  String get close;
  String get retry;
  String get gotIt;
  String get notSet;
  String seconds(int value);
  String autoReconnectIn(int seconds);

  // ---- 导航与启动 ----
  String get navCoordinates;
  String get navWeakNetwork;
  String get navSeam;
  String get navSettings;
  String get driverLoadFailedTitle;
  String get startupIncompleteTitle;
  String get startingTitle;
  String get startupFailedBody;
  String get loadingConfigBody;
  String get errorWidgetBody;

  // ---- 诊断信息 ----
  String diagnosticsSystem(String value);
  String diagnosticsLanguage(String value);
  String diagnosticsComponentLibrary(String value);
  String diagnosticsAccounts(int accounts, int failed);
  String diagnosticsStatus(String status, bool error);
  String diagnosticsSource(String source, String phase, int revision);
  String diagnosticsLastCoordinate(String? receivedAt);
  String diagnosticsProblem(String title, String raw);
  String diagnosticsConnection(bool connected, String? mapId, bool hasPosition);
  String diagnosticsRoleCount(int roles);
  String diagnosticsOverlay(bool active, bool follow, String? warning);
  String diagnosticsDataDirectory(String path);
  String get diagnosticsRecentLogs;

  // ---- 账号模式与登录门 ----
  String get accountTitleCloud;
  String get accountTitleGuest;
  String get credentialSourceCloud;
  String get credentialSourceLocal;
  String get selectBoundAccountFirst;
  String get accountSwitchedReconnect;
  String get failedToGetDirectCredential;
  String get mergeDuplicateIdentity;
  String get localInitIncomplete;
  String get ziplinerSessionExpired;
  String get ziplinerUnavailableLocalStillWorks;
  String get loginIncomplete;
  String get readRolesFailed;
  String get accountOperationIncomplete;
  String get ziplinerStateChanged;
  String get alreadyBoundOther;
  String get gateIntro;
  String get fieldEmailOrUsername;
  String get fieldPassword;
  String get signInZipliner;
  String get useLocalMode;
  String get startingWait;
  String get retryLoadLocalProfile;
  String get exitingTitle;
  String get exitingBody;
  String get driverExitIncompleteTitle;
  String driverExitIncompleteBody(String error);
  String get stayInClient;
  String get exitAndRebootLater;

  // ---- 账号管理 ----
  String get accountManagerTitle;
  String get signOutZiplinerConfirmTitle;
  String get signOutZiplinerConfirmMessage;
  String get signOut;
  String get serverReauthUnsupported;
  String get bindGameAccount;
  String get reloginGameAccount;
  String get localSourceSwitchHint;
  String get cloudSourceSwitchHint;
  String get localGameAccountsTitle;
  String get linkedGameAccountsTitle;
  String savedAccountsCount(int count);
  String linkedAccountsCount(int count);
  String get refreshAccounts;
  String get addLocalAccount;
  String get emptyLocalAccounts;
  String get emptyLinkedAccounts;
  String get removeLocalAccountTitle;
  String get unlinkGameAccountTitle;
  String get unlinkGameAccountShort;
  String removeLocalAccountMessage(String name);
  String unlinkGameAccountMessage(String name);
  String get confirmRemove;
  String get renameAccountTitle;
  String get accountRemovedTitle;
  String get renameTooltip;
  String get localSavedLabel;
  String get ziplinerLinkedLabel;
  String get defaultGameAccountTitle;
  String get defaultGameAccountHint;
  String get defaultAccountBadge;
  String get setAsDefault;
  String get gameRolesTitle;
  String get noGameRoles;
  String serverUid(String serverId, String uid);
  String get currentRoleBadge;
  String get defaultRoleBadge;
  String get setAsAccountDefaultRole;
  String get useThisRole;
  String rolesCount(int count);
  String get loginNeedsCheck;
  String get sklandName;

  // ---- 登录页 ----
  String get methodQr;
  String get methodCode;
  String get loginDefaultTitle;
  String get loginFailed;
  String get loginMethodHint;
  String get bindHint;
  String get localLoginHint;
  String get reloginTitle;
  String get phoneInvalid;
  String get sendingCode;
  String get codeSent;
  String get sendCodeFailed;
  String get codeInvalid;
  String get signingIn;
  String get phoneCodeLoginFailed;
  String get phoneField;
  String get codeField;
  String get sendCode;
  String get qrGenerating;
  String get qrScanPrompt;
  String get qrLoginFailed;
  String get qrWaitingScan;
  String get qrWaitingConfirm;
  String get qrConfirmed;
  String get qrStatusError;
  String get qrPollRetry;
  String get qrInstruction;
  String get refreshQrCode;
  String get emailRequired;
  String get passwordRequired;
  String get skportHint;
  String get emailField;
  String get showPassword;
  String get hidePassword;
  String get emailPasswordLoginFailed;
  String get loginSuccess;
  String get reloginSuccess;
  String get wrongRegion;
  String get reloginMismatch;
  String get reloginIdentityUnknown;

  // ---- 本地存储 ----
  String get guestProfileCorrupted;
  String get guestCredentialInvalid;
  String get legacyDataUnreadable;
  String get legacyDataInvalid;
  String get migrationUnconfirmed;
  String get guestProfileMissing;
  String get localSaveUnconfirmed;
  String get localAccountMissing;
  String get tokenEmpty;
  String get credentialEmpty;

  // ---- 定位服务 ----
  String get openEndfieldPrompt;
  String openGameWindowPrompt(String name);
  String get sourceDirect;
  String get sourceShared;
  String get statusDisconnected;
  String get statusReconnecting;
  String get statusConnecting;
  String get bindRolesFirst;
  String get statusNotLoggedIn;
  String get warningLoginRequired;
  String get noEndfieldRoles;
  String get warningSomeAccountsFailed;
  String get policyRequiredMessage;
  String statusConnectedWaiting(String role);
  String get authRefreshMessage;
  String get roleMissingLocalCredential;
  String get connectionFailed;
  String get statusGameDetected;
  String get statusPositionUpdated;
  String get loadFailed;
  String get statusDisconnectedMessage;
  String get copyCoordinates;
  String get coordinatesCopied;
  String get copyCoordinatesFailed;
  String get switchRole;
  String roleWithServer(String name, String serverId);
  String get agreePolicyTitle;
  String get agreePolicyMessage;
  String get agreeAndConnect;
  String get fixLogin;
  String get fixRelogin;
  String get fixReconnect;
  String get sectionStatus;
  String get syncedToWebsite;
  String get sectionRoles;
  String get notSelected;
  String roleServerLine(String name, String serverId);
  String get sectionMap;
  String updateBannerText(String version);
  String get goDownload;
  String get welcomeTitle;
  String get welcomeStep1Cloud;
  String get welcomeStep1Local;
  String get welcomeStep1Detail;
  String get welcomeStep2;
  String get welcomeStep2Detail;
  String get welcomeStep3;
  String get welcomeStep3Detail;
  String get helpButton;

  // ---- 友好错误说明 ----
  String get feSessionTakenOver;
  String get feSessionTakenOverHint;
  String get feSessionTakenOverTitle;
  String get feSessionTakenOverLongHint;
  String get feConnectionClosedByServer;
  String get feNoMessage;
  String get feConfirmLoggedInHint;
  String get feReconnectOrReloginHint;
  String get feNoEndfieldRolesTitle;
  String get feNoEndfieldRolesHint;
  String get fePolicyTitle;
  String get fePolicyHint;
  String get feLoginExpiredTitle;
  String get feLoginExpiredHint;
  String get feNoCoordinatesTitle;
  String get feNoCoordinatesHint;
  String get feNetworkTitle;
  String get feNetworkHint;
  String get feConnectionInterrupted;
  String get feConnectionInterruptedHint;

  // ---- 蹭缝 ----
  String get seamMarkManual;
  String get seamHorizontalRangeSplit;
  String get chartHeight;
  String get chartHeightAxis;
  String get chartSpeedLabel;
  String get chartSpeedAxis;
  String get waitingSpeedData;
  String get effectiveTime;
  String get targetHeightTitle;
  String get recordControlTitle;
  String get recordControlFooter;
  String get seamRecordTitle;
  String get start;
  String get end;
  String get currentHeightTitle;
  String get targetHeightSubtitle;
  String get markHeightTitle;
  String get markHeightSubtitle;
  String get markPoint;
  String get chartSectionTitle;
  String get liveStatsTitle;
  String get resultTitle;
  String get segmentsTitle;
  String segmentLabel(int index);
  String get invalidHeight;
  String get clearTargetHint;
  String get seamStatusReady;
  String get seamStatusConnectFirst;
  String seamStatusStartIn(int seconds);
  String get seamStatusWaiting;
  String get seamStatusResting;
  String get seamStatusRecording;
  String get metricStartHeight;
  String get metricEndHeight;
  String get metricRemainingHeight;
  String get metricEta;
  String get metricEffectiveDuration;
  String get metricRecentSpeed;
  String get metricAverageSpeed;
  String formatHeight(double value);

  String formatSpeed(double? value);
  String readoutRemainingHeight(String height);
  String readoutRecentSpeed(String speed);
  String readoutAverageSpeed(String speed);
  String get seamOverlayTitle;
  String get seamOverlaySubtitle;
  String get seamStoppedFalling;
  String get seamStoppedJumping;
  String get metricStopReason;
  String get chartSeam;
  String get chartSeamAxis;
  String get chartFaceSlopeLeft;
  String get chartFaceSlopeRight;

  /// 岩缝二面角：两面内部二面角的补角（180° − 内部二面角），数值越大
  /// 缝越深；由统一朝向人物侧的完整 XYZ 法向量计算。
  String get chartSeamDihedralAngle;

  /// 岩缝俯视角：水平截面开口角的补角——法向量去掉 Y 分量重新归一化后
  /// 计算；轴线竖直时与二面角相等。
  String get chartSeamPlanViewAngle;
  String get chartSeamGradient;
  String get chartWallSlope;
  String get chartClimbSlopeEstimate;
  String get chartSeamWaiting;
  String get seamAngleExplanation;
  String get exportCoordinates;
  String get importCoordinates;
  String get exportData;
  String get importData;
  String get seamExportDone;
  String seamExportFailed(String error);
  String get seamImportDone;
  String get seamImportReplaceWarning;
  String seamImportFailed(String error);
  String get seamImportInvalid;

  // ---- 设置与更新 ----
  String get upToDate;
  String upToDateWithVersion(String version);
  String get updateInstructionsAndroid;
  String get updateInstructionsWindows;
  String get updateInstructionsLinux;
  String get updateInstructionsOther;
  String newVersionTitle(String version);
  String newVersionMessage(String currentVersion, String instructions);
  String get openReleasesPage;
  String get downloadPackage;
  String get later;
  String get cannotOpenLinkTitle;
  String get cannotOpenLinkMessage;
  String get copyLink;
  String get linkCopied;
  String get downloadLinkTitle;
  String get checkerNoReleases;
  String checkerCheckFailedWithStatus(int status);
  String get checkerNoStable;
  String checkerNewVersion(String tag);
  String get checkerCheckFailedNetwork;
  String get settingsOverlaySection;
  String get settingsOverlayFooter;
  String get overlaySize;
  String get sizeSmall;
  String get sizeMedium;
  String get sizeLarge;
  String get decimalsSetting;
  String get decimalsInteger;
  String decimalsDigits(int count);
  String get settingsCoordinatesSection;
  String get keepScreenOn;
  String get keepScreenOnSubtitle;
  String get helpAndAbout;
  String get helpAndAboutFooter;
  String get mapNamesAndHeights;
  String get checkForUpdates;
  String currentVersion(String version);
  String get openDataFolder;
  String get copyDiagnostics;
  String get copyDiagnosticsSubtitle;
  String get diagnosticsCopied;
  String get reportIssue;
  String get projectHomepage;
  String get versionLabel;

  // ---- 使用帮助 ----
  String get helpTitle;
  String get helpSectionQuickStart;
  String get helpSectionFaq;
  String get helpSectionMore;
  String get submitIssue;
  String get faqStep1Title;
  String get faqStep1Body;
  String get faqStep2Title;
  String get faqStep2Body;
  String get faqStep3Title;
  String get faqStep3Body;
  String get faqNoCoordinatesTitle;
  String get faqNoCoordinatesBody;
  String get faqLoginExpiredTitle;
  String get faqLoginExpiredBody;
  String get faqCoordinateWindowTitle;
  String get faqCoordinateWindowBody;
  String get faqFollowTitle;
  String get faqFollowBody;
  String get faqHotkeyTitle;
  String get faqHotkeyBody;
  String get faqSafetyTitle;
  String get faqSafetyBody;
  String get faqOtherToolsTitle;
  String get faqOtherToolsBody;
  String get faqSmartScreenTitle;
  String get faqSmartScreenBody;
  String get faqCrashTitle;
  String get faqCrashBody;

  // ---- 弱网 ----
  String get wnMaximumTitle;
  String get wnToggleHotkeyTitle;
  String get wnReleaseHotkeyTitle;
  String get wnHotkeyUsedByOverlay;
  String get wnHotkeyUsedByWeakNetwork;
  String get wnSectionTitle;
  String get wnSectionFooterSupported;
  String get wnSectionFooterUnsupported;
  String get wnEnableTitle;
  String get wnReleaseTitle;
  String get wnReleaseSubtitle;
  String get wnMaximumSubtitle;
  String get wnHowToConnect;
  String get wnHowToConnectBody;
  String get wnShowOverlayTitle;
  String get wnHotkeysSection;
  String get wnToggleFeature;
  String get wnCaptureHint;
  String get wnCapturePrompt;
  String get riskDialogTitle;
  String get riskBody1;
  String get riskBoldAdmin;
  String get riskBody2;
  String get riskWarning1;
  String get riskBody3;
  String get riskBoldAuto;
  String get riskBody4;
  String get riskBoldOff;
  String get riskBody5;
  String get riskWarning2;
  String get riskBody6;
  String get riskBoldNoOfficial;
  String get riskBoldDecide;
  String get riskAcknowledge;
  String riskAcknowledgeCountdown(int seconds);
  String get wnStatusUnsupported;
  String get wnStatusRestoring;
  String get wnStatusPreparingHotkey;
  String get wnStatusDisabled;
  String get wnStatusConnecting;
  String get wnStatusWaitingGame;
  String get wnStatusTransparentOnly;
  String get wnStatusWaitingCoordinates;
  String wnStatusHolding(int? remaining);
  String get wnStatusDetecting;
  String get wnOverlayOff;
  String get wnOverlayWaitingGame;
  String get wnOverlayForwarding;
  String get wnOverlayWaitingCoordinates;
  String get wnOverlayReleased;
  String get wnOverlayOn;
  String wnOverlayActive(int elapsed, int maximum);
  String get wnCoordinateStatusPrompt;
  String get driverHelp;
  String get wnDriverError;
  String get wnReleaseDone;
  String wnCleanupUncertain(String error);
  String get wnSameHotkey;
  String get wnSwitchWindowBusy;
  String get wnHelperWindowsOnly;
  String get wnHelperMissing;
  String wnHelperStartConfirmTimeout(int pid);
  String get wnHelperNotElevated;
  String get wnHelperStartFailed;
  String get wnHelperExitNoUnload;
  String get wnHelperDisconnected;
  String get wnHelperNotReady;
  String get wnHelperUnloadIncomplete;
  String wnHelperElevationUnknown(int code);
  String get wnHelperNotAdmin;
  String get wnHelperDenied;
  String wnHelperStartFailedCode(int code);
  String get wnHelperNoProcessHandle;
  String get wnHelperNoPid;
  String wnHelperStatusQueryFailed(int pid);
  String wnHelperExited(int pid, int exitCode);
  String get wnPositionPrompt;
  String get wnFetchingHeights;
  String get wnNoHeightLimits;
  String get wnConnectedAutoConfirm;

  // ---- 悬浮窗 ----
  String get overlayWindowTitle;
  String get overlayWindowExited;
  String get overlayWindowStartFailed;
  String overlayHotkeyUnavailable(String label);
  String overlayOpenFailed(String error);
  String overlayGameWindowNotFound(String name);
  String get overlaySectionTitle;
  String overlaySectionFooter(String hotkey);
  String get showCoordinatesInOverlay;
  String get targetCoordinateTitle;
  String get targetNotSet;
  String targetSet(String x, String y, String z);
  String get edit;
  String get setup;
  String get localRelayTitle;
  String get relayOff;
  String relayPortInUse(int port);
  String relayPortFailed(int port);
  String get hotkeyTitle;
  String get setHotkey;
  String get gameWindowTitle;
  String get followGameWindow;
  String get followGameWindowSubtitle;
  String get displayPositionTitle;
  String get offsetHorizontal;
  String get offsetVertical;
  String switchWindowFailed(String error);
  String get overlayHintTitle;
  String overlayHintBody(String hotkey);
  String get overlayHintFollowSuffix;
  String get overlayHintDragSuffix;
  String get overlayViewConnecting;
  String get overlayCoordinatesLabel;
  String get overlayGameWindowNotFoundShort;
  String overlayHideHint(String hotkey);
  String get overlayTargetLabel;
  String get overlayReturnMain;
  String get hotkeyCaptureUnsupported;
  String get hotkeyCapturePrompt;
  String get relayEditorDescription;
  String get relayAllowOthers;
  String get portLabel;
  String get portRangeError;
  String get targetEditorDescription;
  String get pasteCoordinates;
  String get clearTarget;
  String get targetInvalid;
  String get clipboardReadFailed;
  String get clipboardNoCoordinates;
  String get placementTop;
  String get placementTopRight;
  String get placementRight;
  String get placementBottomRight;
  String get placementBottom;
  String get placementBottomLeft;
  String get placementLeft;
  String get placementTopLeft;

  // ---- 地图配置 ----
  String get mapNamesWaiting;
  String get mapLoadFailed;
  String get heightsLoadFailed;
  String mapStatusErrorCached(String error);
  String get mapStatusRefreshingCached;
  String get mapStatusLoading;
  String get mapCached;
  String mapCachedAt(String time);
  String mapLoadedAt(String time);
  String mapFetchedDate(int month, int day);
  String get heightNone;
  String get mapConfigTitle;
  String get refreshTooltip;
  String get mapConfigDescription;
  String get retryMapTooltip;
  String get noRegionConfig;
  String get noRegionLimits;
  String regionLimits(String low, String high);

  // ---- 平台 ----
  String get pickGameWindow;
  String get refreshWindowList;
  String get pickGameWindowDescription;
  String get endfieldDefault;
  String get noWindowsAvailable;
  String get folderOpenFailedCopied;
  String get folderOpenFailedManual;

  // ---- 森空岛 / 定位传输 ----
  String get csrfTokenMissing;
  String get apiBadRequest;
  String get apiUnauthorized;
  String get apiForbidden;
  String get apiNotFound;
  String get apiConflict;
  String get apiEmailUnverified;
  String get apiTooManyRequests;
  String get apiServerUnavailable;
  String apiRequestFailed(int status);
  String get apiNetworkTimeout;
  String get apiBadCertificate;
  String get apiCancelled;
  String get apiNetworkFailed;
  String get skGenerateQrFailed;
  String get skScanStatusFailed;
  String get skScanFailed;
  String get skQrLoginFailed;
  String get skEmailPasswordLoginFailed;
  String get skSendCodeFailed;
  String get skPhoneCodeLoginFailed;
  String skTokenInvalidOrExpired(String message);
  String get skGrantFailed;
  String get skCredentialFailed;
  String get skWebSocketTokenFailed;
  String get skMapInfoFailed;
  String get skAgreePolicyFailed;
  String get skNoEndfieldRoles;
  String get skConnectionTimeout;
  String get skConnectionFailed;
  String skRequestFailed(int status);
  String get skUnparseableResponse;
  String serverClosedConnection(String? code, String? message);
  String get invalidWebSocketMessage;
  String get cannotConnectPositionService;
  String get noPositionFor30s;
  String get webSocketClosed;
  String get webSocketDisconnected;
}

/// 英文文案。
class AppStringsEn extends AppStrings {
  const AppStringsEn();

  @override
  String get cancel => 'Cancel';
  @override
  String get save => 'Save';
  @override
  String get close => 'Close';
  @override
  String get retry => 'Retry';
  @override
  String get gotIt => 'Got it';
  @override
  String get notSet => 'Not set';
  @override
  String seconds(int value) => '$value s';
  @override
  String autoReconnectIn(int seconds) => 'Auto-reconnect in ${seconds}s';

  @override
  String get navCoordinates => 'Coordinates';
  @override
  String get navWeakNetwork => 'Weak network';
  @override
  String get navSeam => 'Wall shuffle';
  @override
  String get navSettings => 'Settings';
  @override
  String get driverLoadFailedTitle => 'Network driver failed to load';
  @override
  String get startupIncompleteTitle => 'Startup incomplete';
  @override
  String get startingTitle => 'Starting…';
  @override
  String get startupFailedBody =>
      'Initialization failed. Please retry. If the client still fails to start, provide the client logs.';
  @override
  String get loadingConfigBody => 'Loading configuration, please wait.';
  @override
  String get errorWidgetBody =>
      'Something went wrong. Go to "Settings → Copy diagnostics" and report it on the project homepage.';

  @override
  String diagnosticsSystem(String value) => 'System: $value';
  @override
  String diagnosticsLanguage(String value) => 'Language: $value';
  @override
  String diagnosticsComponentLibrary(String value) => 'Design system: $value';
  @override
  String diagnosticsAccounts(int accounts, int failed) =>
      'Accounts: $accounts, sign-in failures: $failed';
  @override
  String diagnosticsStatus(String status, bool error) =>
      'Status: $status${error ? ' (error)' : ''}';
  @override
  String diagnosticsSource(String source, String phase, int revision) =>
      'Position source: $source, phase: $phase, revision: $revision';
  @override
  String diagnosticsLastCoordinate(String? receivedAt) =>
      'Last coordinate: ${receivedAt ?? 'no live coordinates'}';
  @override
  String diagnosticsProblem(String title, String raw) =>
      'Problem: $title / $raw';
  @override
  String diagnosticsConnection(
    bool connected,
    String? mapId,
    bool hasPosition,
  ) =>
      'Connected: $connected, map: ${mapId ?? '-'}, has coordinates: $hasPosition';
  @override
  String diagnosticsRoleCount(int roles) => 'Roles: $roles';
  @override
  String diagnosticsOverlay(bool active, bool follow, String? warning) =>
      'Coordinate window: ${active ? 'open' : 'closed'}, follow: $follow'
      '${warning == null ? '' : ', $warning'}';
  @override
  String diagnosticsDataDirectory(String path) => 'Data directory: $path';
  @override
  String get diagnosticsRecentLogs => 'Recent logs:';

  @override
  String get accountTitleCloud => 'Zipliner account';
  @override
  String get accountTitleGuest => 'Local guest';
  @override
  String get credentialSourceCloud => 'Zipliner linked account';
  @override
  String get credentialSourceLocal => 'Local account';
  @override
  String get selectBoundAccountFirst => 'Select a linked game account first';
  @override
  String get accountSwitchedReconnect => 'Account switched, please reconnect';
  @override
  String get failedToGetDirectCredential =>
      'Could not obtain local credentials for the linked account. Please sign in to the game account again.';
  @override
  String get mergeDuplicateIdentity =>
      'Local account merge found a duplicate ID; the original credentials were kept.';
  @override
  String get localInitIncomplete =>
      'Local account initialization or migration did not finish. The old credentials were kept; click retry and do not clear the app data.';
  @override
  String get ziplinerSessionExpired =>
      'Your Zipliner session has expired. Sign in again or use local mode.';
  @override
  String get ziplinerUnavailableLocalStillWorks =>
      'Zipliner is temporarily unavailable; local accounts still work.';
  @override
  String get loginIncomplete =>
      'Sign-in did not finish. Check your network and retry.';
  @override
  String get readRolesFailed => 'Could not load roles right now, please retry.';
  @override
  String get accountOperationIncomplete =>
      'The account operation did not finish, please retry.';
  @override
  String get ziplinerStateChanged =>
      'The Zipliner sign-in state changed. Please reopen the binding page.';
  @override
  String get alreadyBoundOther =>
      'This game account is already linked to another Zipliner account.';
  @override
  String get gateIntro =>
      'Sign in to Zipliner to sync linked accounts and share your live location with the website. You can also use local mode, where credentials never leave this device.';
  @override
  String get fieldEmailOrUsername => 'Email or username';
  @override
  String get fieldPassword => 'Password';
  @override
  String get signInZipliner => 'Sign in to Zipliner';
  @override
  String get useLocalMode => 'Use local mode';
  @override
  String get startingWait => 'Starting, please wait…';
  @override
  String get retryLoadLocalProfile => 'Retry loading the local profile';
  @override
  String get exitingTitle => 'Exiting…';
  @override
  String get exitingBody =>
      'Disconnecting and cleaning up network resources, please wait.';
  @override
  String get driverExitIncompleteTitle => 'Network driver did not exit cleanly';
  @override
  String driverExitIncompleteBody(String error) =>
      'Weak network has stopped, but the driver was not fully unloaded. Exit other network tools and, if necessary, restart the computer to finish the cleanup.\n\n$error';
  @override
  String get stayInClient => 'Stay in the client';
  @override
  String get exitAndRebootLater => 'Exit and restart later';

  @override
  String get accountManagerTitle => 'Account manager';
  @override
  String get signOutZiplinerConfirmTitle => 'Sign out of Zipliner?';
  @override
  String get signOutZiplinerConfirmMessage =>
      'Signing out stops the current position sync and removes this Zipliner account\'s direct credentials saved on this device. To only switch the positioning account, use "Account manager".';
  @override
  String get signOut => 'Sign out';
  @override
  String get serverReauthUnsupported =>
      'The server does not yet support secure re-authentication for this account. Update the backend and retry.';
  @override
  String get bindGameAccount => 'Link game account';
  @override
  String get reloginGameAccount => 'Re-authenticate game account';
  @override
  String get localSourceSwitchHint =>
      'Local account · switch to Zipliner linked account';
  @override
  String get cloudSourceSwitchHint =>
      'Zipliner linked account · switch to local account';
  @override
  String get localGameAccountsTitle => 'Local game accounts';
  @override
  String get linkedGameAccountsTitle => 'Linked game accounts';
  @override
  String savedAccountsCount(int count) => '$count accounts saved';
  @override
  String linkedAccountsCount(int count) => '$count accounts linked';
  @override
  String get refreshAccounts => 'Refresh accounts';
  @override
  String get addLocalAccount => 'Add local account';
  @override
  String get emptyLocalAccounts =>
      'No local accounts yet. Use the button in the top-right corner to add one.';
  @override
  String get emptyLinkedAccounts =>
      'No linked game accounts yet. Use the button in the top-right corner to link one.';
  @override
  String get removeLocalAccountTitle => 'Remove local account';
  @override
  String get unlinkGameAccountTitle => 'Unlink game account';
  @override
  String get unlinkGameAccountShort => 'Unlink';
  @override
  String removeLocalAccountMessage(String name) =>
      'Remove "$name"? The binding on the Zipliner website will not be deleted.';
  @override
  String unlinkGameAccountMessage(String name) =>
      'Unlink "$name"? The binding on the Zipliner website will also be removed; local credentials are not affected.';
  @override
  String get confirmRemove => 'Remove';
  @override
  String get renameAccountTitle => 'Rename account';
  @override
  String get accountRemovedTitle => 'Account removed';
  @override
  String get renameTooltip => 'Rename';
  @override
  String get localSavedLabel => 'Saved locally';
  @override
  String get ziplinerLinkedLabel => 'Zipliner linked';
  @override
  String get defaultGameAccountTitle => 'Default game account';
  @override
  String get defaultGameAccountHint =>
      'Used first when no role is selected manually.';
  @override
  String get defaultAccountBadge => 'Default';
  @override
  String get setAsDefault => 'Set default';
  @override
  String get gameRolesTitle => 'Game roles';
  @override
  String get noGameRoles =>
      'No game roles found. Link one in Skland / SKPort first.';
  @override
  String serverUid(String serverId, String uid) =>
      'Server $serverId · UID $uid';
  @override
  String get currentRoleBadge => 'Current';
  @override
  String get defaultRoleBadge => 'Default role';
  @override
  String get setAsAccountDefaultRole => 'Set as default role';
  @override
  String get useThisRole => 'Use this role';
  @override
  String rolesCount(int count) => '$count roles';
  @override
  String get loginNeedsCheck => 'Sign-in needs to be checked';
  @override
  String get sklandName => 'Skland';

  @override
  String get methodQr => 'QR code';
  @override
  String get methodCode => 'Verification code';
  @override
  String get loginDefaultTitle => 'Sign in';
  @override
  String get loginFailed => 'Sign-in failed';
  @override
  String get loginMethodHint =>
      'Players on the Chinese server are recommended to sign in with the Skland app by QR code; international players should choose "SKPort".';
  @override
  String get bindHint =>
      'The account will be linked to the current Zipliner account; credentials are stored encrypted on Zipliner and used to share your live position.';
  @override
  String get localLoginHint =>
      'Sign-in details are sent directly to Hypergryph / Skland. Credentials are encrypted by the system and kept on this device only; they are never uploaded to any third-party server.';
  @override
  String get reloginTitle => 'Sign in again';
  @override
  String get phoneInvalid => 'Enter an 11-digit phone number';
  @override
  String get sendingCode => 'Sending verification code...';
  @override
  String get codeSent => 'Verification code sent';
  @override
  String get sendCodeFailed => 'Failed to send the verification code';
  @override
  String get codeInvalid => 'Enter a 6-digit verification code';
  @override
  String get signingIn => 'Signing in...';
  @override
  String get phoneCodeLoginFailed => 'Phone verification code sign-in failed';
  @override
  String get phoneField => 'Phone number';
  @override
  String get codeField => 'Verification code';
  @override
  String get sendCode => 'Send code';
  @override
  String get qrGenerating => 'Generating QR code...';
  @override
  String get qrScanPrompt => 'Scan with the Skland app';
  @override
  String get qrLoginFailed => 'QR sign-in failed';
  @override
  String get qrWaitingScan => 'Waiting for scan';
  @override
  String get qrWaitingConfirm => 'Waiting for confirmation';
  @override
  String get qrConfirmed => 'Confirmed, signing in…';
  @override
  String get qrStatusError => 'Abnormal QR status';
  @override
  String get qrPollRetry => 'Cannot query the QR status right now, retrying…';
  @override
  String get qrInstruction =>
      'Open the Skland app, tap "Scan" at the top-left of the home page, scan the QR code above and confirm on your phone.';
  @override
  String get refreshQrCode => 'Refresh QR code';
  @override
  String get emailRequired => 'Enter an email address';
  @override
  String get passwordRequired => 'Enter a password';
  @override
  String get skportHint =>
      'SKPort is for international accounts and signs in via as.gryphline.com.';
  @override
  String get emailField => 'Email';
  @override
  String get showPassword => 'Show password';
  @override
  String get hidePassword => 'Hide password';
  @override
  String get emailPasswordLoginFailed => 'Email and password sign-in failed';
  @override
  String get loginSuccess => 'Signed in';
  @override
  String get reloginSuccess => 'Signed in again';
  @override
  String get wrongRegion =>
      'Please sign in to the region of the original account.';
  @override
  String get reloginMismatch =>
      'Could not confirm that the original account was signed in; the original credentials are unchanged. Sign in with the original account, or add a new account in the account manager.';
  @override
  String get reloginIdentityUnknown =>
      'Could not confirm the account identity; the original credentials are unchanged.';

  @override
  String get guestProfileCorrupted =>
      'The local guest profile is malformed; the old credentials were not deleted.';
  @override
  String get guestCredentialInvalid =>
      'Local guest credential validation failed; the old credentials were not deleted.';
  @override
  String get legacyDataUnreadable =>
      'The legacy account data could not be read; migration stopped and no credentials were overwritten.';
  @override
  String get legacyDataInvalid =>
      'Legacy account data validation failed; migration stopped.';
  @override
  String get migrationUnconfirmed =>
      'The local account migration write could not be confirmed, please retry; the old credentials are kept.';
  @override
  String get guestProfileMissing =>
      'The local guest profile is missing; do not clear the app data.';
  @override
  String get localSaveUnconfirmed =>
      'The local profile save could not be confirmed, please retry.';
  @override
  String get localAccountMissing => 'The local account does not exist';
  @override
  String get tokenEmpty => 'Token is empty';
  @override
  String get credentialEmpty => 'Account credentials are empty';

  @override
  String get openEndfieldPrompt => 'Please open Endfield';
  @override
  String openGameWindowPrompt(String name) =>
      'Please open the selected game window ($name)';
  @override
  String get sourceDirect => 'Skland direct';
  @override
  String get sourceShared => 'Zipliner shared positioning';
  @override
  String get statusDisconnected => 'Not connected';
  @override
  String get statusReconnecting => 'Reconnecting...';
  @override
  String get statusConnecting => 'Connecting...';
  @override
  String get bindRolesFirst =>
      'Link game accounts and roles in the account manager first';
  @override
  String get statusNotLoggedIn => 'Not signed in';
  @override
  String get warningLoginRequired =>
      'Sign in before connecting the coordinate sync';
  @override
  String get noEndfieldRoles => 'No Endfield roles found';
  @override
  String get warningSomeAccountsFailed =>
      'Some accounts failed to sign in. Sign in again in the account manager.';
  @override
  String get policyRequiredMessage =>
      'The Skland position-sharing policy must be accepted';
  @override
  String statusConnectedWaiting(String role) =>
      'Connected: $role, waiting for coordinates...';
  @override
  String get authRefreshMessage =>
      'Position service authentication interrupted; refreshing credentials';
  @override
  String get roleMissingLocalCredential =>
      'This role uses Zipliner positioning; no Skland credentials are saved on this device.';
  @override
  String get connectionFailed => 'Connection failed';
  @override
  String get statusGameDetected =>
      'Endfield detected, waiting for the game to finish starting';
  @override
  String get statusPositionUpdated => 'Coordinates updated';
  @override
  String get loadFailed => 'Failed to load';
  @override
  String get statusDisconnectedMessage => 'Disconnected';
  @override
  String get copyCoordinates => 'Copy coordinates';
  @override
  String get coordinatesCopied => 'Coordinates copied';
  @override
  String get copyCoordinatesFailed => 'Could not copy coordinates';
  @override
  String get switchRole => 'Switch role';
  @override
  String roleWithServer(String name, String serverId) =>
      '$name (server $serverId)';
  @override
  String get agreePolicyTitle => 'Accept the position-sharing policy';
  @override
  String get agreePolicyMessage =>
      'Skland\'s "position sharing" only delivers coordinates after the role accepts the related policy. Confirming calls Skland\'s accept endpoint with the current role, the same as enabling "position sharing" in the Skland map tool.';
  @override
  String get agreeAndConnect => 'Accept and connect';
  @override
  String get fixLogin => 'Sign in';
  @override
  String get fixRelogin => 'Sign in again';
  @override
  String get fixReconnect => 'Reconnect';
  @override
  String get sectionStatus => 'Status';
  @override
  String get syncedToWebsite => 'Synced to the Zipliner website';
  @override
  String get sectionRoles => 'Role';
  @override
  String get notSelected => 'Not selected';
  @override
  String roleServerLine(String name, String serverId) =>
      '$name · server $serverId';
  @override
  String get sectionMap => 'Map';
  @override
  String updateBannerText(String version) =>
      'New version $version found. Download and extract it over the old files; accounts and settings are kept.';
  @override
  String get goDownload => 'Download';
  @override
  String get welcomeTitle => 'Welcome to Zipliner Client';
  @override
  String get welcomeStep1Cloud => 'Link a game account';
  @override
  String get welcomeStep1Local => 'Sign in to a Skland account';
  @override
  String get welcomeStep1Detail =>
      'The Skland app QR code is recommended; international players should choose SKPort.';
  @override
  String get welcomeStep2 => 'Enable position sharing';
  @override
  String get welcomeStep2Detail =>
      'The tool detects and prompts you to enable it with one tap; you can also enable it in the bottom-right of the Skland map tool.';
  @override
  String get welcomeStep3 => 'Enter the game';
  @override
  String get welcomeStep3Detail =>
      'Coordinates appear automatically after the role signs in; disconnects reconnect automatically.';
  @override
  String get helpButton => 'Help';

  @override
  String get feSessionTakenOver =>
      'The position connection was taken over by another session';
  @override
  String get feSessionTakenOverHint =>
      'Close the conflicting live position connection, then reconnect manually.';
  @override
  String get feSessionTakenOverTitle =>
      'The position connection was closed by the server';
  @override
  String get feSessionTakenOverLongHint =>
      'The position of this role may already have been taken over by another session. Close the conflicting live position connection, then reconnect manually.';
  @override
  String get feConnectionClosedByServer =>
      'The position service closed the connection';
  @override
  String get feNoMessage => 'No message';
  @override
  String get feConfirmLoggedInHint =>
      'Make sure the current game role is signed in; the tool retries automatically.';
  @override
  String get feReconnectOrReloginHint =>
      'Reconnect and retry; if it still fails, sign in to the game account again in the account manager.';
  @override
  String get feNoEndfieldRolesTitle => 'No Endfield roles on this account';
  @override
  String get feNoEndfieldRolesHint =>
      'Link an Endfield role in the Skland app first, then tap "Reconnect".';
  @override
  String get fePolicyTitle =>
      'The Skland position-sharing policy must be accepted';
  @override
  String get fePolicyHint =>
      'Skland only delivers coordinates after the related policy is accepted. Tap the button below to accept with one tap, the same as enabling "position sharing" in the Skland map tool.';
  @override
  String get feLoginExpiredTitle => 'Sign-in expired';
  @override
  String get feLoginExpiredHint =>
      'Skland sign-ins expire, for example after changing the password elsewhere. Sign in to this account again in "Account manager".';
  @override
  String get feNoCoordinatesTitle => 'No coordinates received';
  @override
  String get feNoCoordinatesHint =>
      'Enter the game and sign in with this role first; if you are already in the game, check that "position sharing" is enabled in the Skland map tool. The tool retries automatically.';
  @override
  String get feNetworkTitle => 'Network connection failed';
  @override
  String get feNetworkHint =>
      'Check the computer or phone network; the tool retries automatically.';
  @override
  String get feConnectionInterrupted => 'Connection interrupted';
  @override
  String get feConnectionInterruptedHint => 'Reconnecting automatically.';

  @override
  String get seamMarkManual => 'Manual marker';
  @override
  String get seamHorizontalRangeSplit => 'Auto · Horizontal range';
  @override
  String get chartHeight => 'Height';
  @override
  String get chartHeightAxis => 'Height (m)';
  @override
  String get chartSpeedLabel => '1-min average climb rate';
  @override
  String get chartSpeedAxis => 'Speed (m/s)';
  @override
  String get waitingSpeedData => 'Waiting for speed data';
  @override
  String get effectiveTime => 'Active time';
  @override
  String get targetHeightTitle => 'Target height';
  @override
  String get recordControlTitle => 'Recording controls';
  @override
  String get recordControlFooter =>
      'The timer pauses automatically if your height remains unchanged for 5 seconds.';
  @override
  String get seamRecordTitle => 'Wall shuffle recording';
  @override
  String get start => 'Start';
  @override
  String get end => 'Stop';
  @override
  String get currentHeightTitle => 'Current height (Y)';
  @override
  String get targetHeightSubtitle =>
      'Used to estimate the remaining height and time';
  @override
  String get markHeightTitle => 'Mark current height';
  @override
  String get markHeightSubtitle =>
      'Add a marker to the chart and start a new segment.';
  @override
  String get markPoint => 'Add marker';
  @override
  String get chartSectionTitle => 'Recording chart';
  @override
  String get liveStatsTitle => 'Live statistics';
  @override
  String get resultTitle => 'Recording summary';
  @override
  String get segmentsTitle => 'Segments';
  @override
  String segmentLabel(int index) => 'Segment ${index + 1}';
  @override
  String get invalidHeight => 'Enter a valid height';
  @override
  String get clearTargetHint => 'Leave empty to clear the target';
  @override
  String get seamStatusReady => 'Ready to start recording';
  @override
  String get seamStatusConnectFirst =>
      'Connect your character on the Coordinates page first.';
  @override
  String seamStatusStartIn(int seconds) => 'Recording starts in ${seconds}s';
  @override
  String get seamStatusWaiting => 'Waiting for live coordinates';
  @override
  String get seamStatusResting => 'Paused';
  @override
  String get seamStatusRecording => 'Recording';
  @override
  String get metricStartHeight => 'Start height';
  @override
  String get metricEndHeight => 'End height';
  @override
  String get metricRemainingHeight => 'Remaining height';
  @override
  String get metricEta => 'Estimated time remaining';
  @override
  String get metricEffectiveDuration => 'Active duration';
  @override
  String get metricRecentSpeed => '1-min average climb rate';
  @override
  String get metricAverageSpeed => 'Average climb rate';
  @override
  String formatHeight(double value) => '${value.toStringAsFixed(3)} m';
  @override
  String formatSpeed(double? value) =>
      value == null ? '— m/s' : '${seamSpeedText(value)} m/s';
  @override
  String readoutRemainingHeight(String height) => 'Remaining height $height';
  @override
  String readoutRecentSpeed(String speed) => '1-min average climb rate $speed';
  @override
  String readoutAverageSpeed(String speed) => 'Average climb rate $speed';
  @override
  String get seamOverlayTitle => 'Show wall shuffle in the coordinate window';
  @override
  String get seamOverlaySubtitle =>
      'Show your climbing progress below the coordinates while recording.';
  @override
  String get seamStoppedFalling =>
      'Recording stopped after a fall was detected.';
  @override
  String get seamStoppedJumping =>
      'Recording stopped after a jump was detected.';
  @override
  String get metricStopReason => 'Stop reason';
  @override
  String get chartSeam => 'Seam geometry';
  @override
  String get chartSeamAxis => 'Angle (°)';
  @override
  String get chartFaceSlopeLeft => 'Left face inclination';
  @override
  String get chartFaceSlopeRight => 'Right face inclination';
  @override
  String get chartSeamDihedralAngle => 'Seam dihedral angle';
  @override
  String get chartSeamPlanViewAngle => 'Seam plan-view angle';
  @override
  String get chartSeamGradient => 'Seam inclination';
  @override
  String get chartWallSlope => 'Face inclination';
  @override
  String get chartClimbSlopeEstimate => 'Estimated climb angle';
  @override
  String get chartSeamWaiting => 'No seam geometry data yet';
  @override
  String get seamAngleExplanation =>
      'Both seam angles are the supplement of the opening angle (180° − opening); '
      'larger means a deeper seam. The dihedral angle uses the full face normals, '
      'the plan-view angle the horizontal cross-section opening; they coincide '
      'when the seam axis is vertical.';
  @override
  String get exportCoordinates => 'Export coordinate data';
  @override
  String get importCoordinates => 'Import coordinate data';
  @override
  String get exportData => 'Export';
  @override
  String get importData => 'Import';
  @override
  String get seamExportDone => 'Coordinate data exported';
  @override
  String seamExportFailed(String error) => 'Export failed: $error';
  @override
  String get seamImportDone => 'Coordinate data imported';
  @override
  String get seamImportReplaceWarning =>
      'Importing will replace the current recording. Any unexported data will be lost. Continue?';
  @override
  String seamImportFailed(String error) => 'Import failed: $error';
  @override
  String get seamImportInvalid => 'Not a valid coordinate data file';

  @override
  String get upToDate => 'Up to date';
  @override
  String upToDateWithVersion(String version) => 'Up to date ($version)';
  @override
  String get updateInstructionsAndroid =>
      'Download and open the APK, then follow the system prompt to update.';
  @override
  String get updateInstructionsWindows =>
      'Exit the client, then extract the Windows archive into the original program directory.';
  @override
  String get updateInstructionsLinux =>
      'Exit the client, then extract the Linux archive and run the new client.';
  @override
  String get updateInstructionsOther =>
      'Open the releases page to see the available packages.';
  @override
  String newVersionTitle(String version) => 'New version $version';
  @override
  String newVersionMessage(String currentVersion, String instructions) =>
      'Current version $currentVersion. $instructions';
  @override
  String get openReleasesPage => 'Open releases page';
  @override
  String get downloadPackage => 'Download package';
  @override
  String get later => 'Later';
  @override
  String get cannotOpenLinkTitle => 'Could not open the download link';
  @override
  String get cannotOpenLinkMessage =>
      'You can copy the link and open it in a browser.';
  @override
  String get copyLink => 'Copy link';
  @override
  String get linkCopied => 'Download link copied';
  @override
  String get downloadLinkTitle => 'Download link';
  @override
  String get checkerNoReleases => 'No released versions yet';
  @override
  String checkerCheckFailedWithStatus(int status) =>
      'Update check failed ($status)';
  @override
  String get checkerNoStable => 'No stable version available';
  @override
  String checkerNewVersion(String tag) => 'New version $tag';
  @override
  String get checkerCheckFailedNetwork =>
      'Update check failed; check the network';
  @override
  String get settingsOverlaySection => 'Coordinate window';
  @override
  String get settingsOverlayFooter =>
      'Follows the app theme; open the separate window from the coordinates page, and toggle it with the shortcut.';
  @override
  String get overlaySize => 'Coordinate window size';
  @override
  String get sizeSmall => 'Small';
  @override
  String get sizeMedium => 'Medium';
  @override
  String get sizeLarge => 'Large';
  @override
  String get decimalsSetting => 'Decimal places';
  @override
  String get decimalsInteger => 'Integer';
  @override
  String decimalsDigits(int count) => '$count decimals';
  @override
  String get settingsCoordinatesSection => 'Coordinates';
  @override
  String get keepScreenOn => 'Keep the screen on while connected';
  @override
  String get keepScreenOnSubtitle =>
      'The phone will not lock automatically while you watch coordinates beside you';
  @override
  String get helpAndAbout => 'Help & about';
  @override
  String get helpAndAboutFooter =>
      'Zipliner mode supports shared live positioning; local mode connects to Skland / SKPort directly. This software is open source under GPL-3.0.';
  @override
  String get mapNamesAndHeights => 'Map names and height limits';
  @override
  String get checkForUpdates => 'Check for updates';
  @override
  String currentVersion(String version) => 'Current version $version';
  @override
  String get openDataFolder => 'Open data folder';
  @override
  String get copyDiagnostics => 'Copy diagnostics';
  @override
  String get copyDiagnosticsSubtitle =>
      'Attach it when reporting an issue; it contains no account credentials';
  @override
  String get diagnosticsCopied => 'Diagnostics copied';
  @override
  String get reportIssue => 'Report an issue';
  @override
  String get projectHomepage => 'Project homepage';
  @override
  String get versionLabel => 'Version';

  @override
  String get helpTitle => 'Help';
  @override
  String get helpSectionQuickStart => 'Quick start';
  @override
  String get helpSectionFaq => 'FAQ';
  @override
  String get helpSectionMore => 'Still stuck?';
  @override
  String get submitIssue => 'Report an issue';
  @override
  String get faqStep1Title => 'Step 1: choose an account mode';
  @override
  String get faqStep1Body =>
      'After signing in to Zipliner you can manage the accounts linked on the website and share your live position with it. You can also use local mode and sign in to Skland / SKPort on this device. Legacy accounts migrate into the local guest profile automatically.';
  @override
  String get faqStep2Title => 'Step 2: enable position sharing';
  @override
  String get faqStep2Body =>
      'Skland only delivers coordinates for roles with "position sharing" enabled. The tool prompts you when it detects it is off; tap "Accept and connect" to enable it in one tap. You can also enable it in the Skland app → Endfield → map tool, bottom-right.';
  @override
  String get faqStep3Title => 'Step 3: enter the game';
  @override
  String get faqStep3Body =>
      'Enter the game and sign in with the matching role; coordinates appear automatically. When the role is offline the tool retries every little while, no manual action needed.';
  @override
  String get faqNoCoordinatesTitle =>
      'It keeps showing "no coordinates received"?';
  @override
  String get faqNoCoordinatesBody =>
      '1. Make sure you are in the game and signed in with the role listed under "Role" above;\n'
      '2. Open the map tool in the Skland app and confirm your position is visible;\n'
      '3. With multiple roles, tap the "Role" row to switch to the correct one.';
  @override
  String get faqLoginExpiredTitle => 'It says "sign-in expired"?';
  @override
  String get faqLoginExpiredBody =>
      'Skland sign-ins expire, including after a password change. Open "Account manager" and tap "Sign in again" on the affected account; no other settings are lost.';
  @override
  String get faqCoordinateWindowTitle => 'How do I use the coordinate window?';
  @override
  String get faqCoordinateWindowBody =>
      'Tap "Open" in "Coordinate window" to open a separate coordinate window while the main window stays in the taskbar. F12 shows or hides the coordinate window by default; when not following the game you can drag it to adjust the position.';
  @override
  String get faqFollowTitle => 'What is "follow the game window"?';
  @override
  String get faqFollowBody =>
      'When enabled, the coordinate window sticks to the chosen position of the game window with a transparent, click-through background that does not block the game. Only the shortcut returns to the main window; if no game window is found, the coordinate window stays clickable.\n'
      'This feature only reads the window position of endfield.exe; it does not read game memory, inject, or send any input to the game.';
  @override
  String get faqHotkeyTitle => 'The shortcut does nothing?';
  @override
  String get faqHotkeyBody =>
      'Try an uncommon key (for example F10, F12, Insert); if that still fails, right-click the tool and "Run as administrator".';
  @override
  String get faqSafetyTitle => 'Could this steal my account or get me banned?';
  @override
  String get faqSafetyBody =>
      'The local guest and direct credentials use the system secure storage and are never uploaded automatically. In Zipliner mode, account bindings are stored on the Zipliner backend and the live position is shared through its positioning service. The weak-network feature has its own risk notice; confirm it before use. The source is open under GPL-3.0 so you can inspect it yourself.';
  @override
  String get faqOtherToolsTitle =>
      'How do other local tools get the coordinates?';
  @override
  String get faqOtherToolsBody =>
      'Skland allows only one connection at a time. Enable the switch in "Coordinate window → Local coordinate relay" and let other tools connect to ws://127.0.0.1:17500 (the port can be changed).\n'
      'After connecting, no sign-in or heartbeat is needed; what you receive is the raw Skland coordinate message, and only coordinate messages.\n'
      'The address only works while this tool is connected to Skland and receiving coordinates; when this tool disconnects the relay closes too, and other tools must reconnect themselves.\n'
      'If it says "the port is used by another program", choose a different port.';
  @override
  String get faqSmartScreenTitle => 'Windows says "protected your PC"?';
  @override
  String get faqSmartScreenBody =>
      'The tool has no code-signing certificate, so Windows blocks unsigned programs. Tap "More info" → "Run anyway".';
  @override
  String get faqCrashTitle => 'Will not start, crashes, or something else?';
  @override
  String get faqCrashBody =>
      'Go to "Settings → Copy diagnostics", then submit an issue on the project homepage and paste it in. The diagnostics contain no account credentials.';

  @override
  String get wnMaximumTitle => 'Maximum weak-network duration';
  @override
  String get wnToggleHotkeyTitle => 'Toggle shortcut';
  @override
  String get wnReleaseHotkeyTitle => 'Release weak-network shortcut';
  @override
  String get wnHotkeyUsedByOverlay =>
      'This key is already used by the coordinate window; choose another';
  @override
  String get wnHotkeyUsedByWeakNetwork =>
      'This key is already used by weak network; choose another';
  @override
  String get wnSectionTitle => 'Weak-network control';
  @override
  String get wnSectionFooterSupported =>
      'Can be enabled in advance. Auto weak-network starts only after valid coordinates arrive. The first enable requires confirming the risk notice and granting administrator permission.';
  @override
  String get wnSectionFooterUnsupported =>
      'This platform only provides coordinates and similar features; weak-network control requires a Windows PC.';
  @override
  String get wnEnableTitle => 'Enable feature';
  @override
  String get wnReleaseTitle => 'Release weak network';
  @override
  String get wnReleaseSubtitle =>
      'Temporarily restore the game connection, then resume detection.';
  @override
  String get wnMaximumSubtitle =>
      '10–30 s. The game client limits how long you can stay inside an area to about 30 seconds.';
  @override
  String get wnHowToConnect => 'How to connect the game';
  @override
  String get wnHowToConnectBody =>
      'Enter the game after enabling weak network. If you are already in the game, sign in again from the login screen, or disconnect the computer from the network and reconnect.';
  @override
  String get wnShowOverlayTitle =>
      'Show weak-network status in the coordinate window';
  @override
  String get wnHotkeysSection => 'Shortcuts';
  @override
  String get wnToggleFeature => 'Toggle feature';
  @override
  String get wnCaptureHint =>
      'Keep pressing letters, numbers, Tab, F1–F24 and similar keys; Ctrl / Alt / Shift can be combined.';
  @override
  String get wnCapturePrompt => 'Press the shortcut combination to use';
  @override
  String get riskDialogTitle => 'Weak-network risk notice';
  @override
  String get riskBody1 =>
      'This weak-network tool is built for parkour ziplines that require a weak network and needs ';
  @override
  String get riskBoldAdmin => 'administrator permission';
  @override
  String get riskBody2 =>
      '. It captures the game\'s network traffic and delays the game\'s network communication. ';
  @override
  String get riskWarning1 =>
      'Never show it off on public video websites, let alone in front of the officials.';
  @override
  String get riskBody3 => '\n\nAfter weak network is enabled, the tool ';
  @override
  String get riskBoldAuto => 'recognizes automatically';
  @override
  String get riskBody4 =>
      ' based on network traffic and the current coordinates. Because the tool cannot judge exactly when you enter an area, to avoid frequent weak network and disconnects during normal play, please ';
  @override
  String get riskBoldOff => 'keep the feature off during regular gameplay';
  @override
  String get riskBody5 =>
      ', and release the weak network promptly when it misjudges.\n\nWeak-network operations ';
  @override
  String get riskWarning2 => 'carry risks';
  @override
  String get riskBody6 =>
      ', possibly causing latency, reconnections or abnormal game state. Weak-network tools including NetLimiter have never been punished so far, but that ';
  @override
  String get riskBoldNoOfficial =>
      'does not mean official permission, and absolute safety in the future cannot be guaranteed.';
  @override
  String get riskBoldDecide =>
      ' Please decide whether to continue after understanding the risks.';
  @override
  String get riskAcknowledge => 'I understand, continue';
  @override
  String riskAcknowledgeCountdown(int seconds) =>
      'I understand, continue ($seconds s)';
  @override
  String get wnStatusUnsupported => 'Weak network is only supported on Windows';
  @override
  String get wnStatusRestoring =>
      'Shutting down weak network and confirming the takeover is reverted…';
  @override
  String get wnStatusPreparingHotkey =>
      'Preparing the shortcut; please grant administrator permission';
  @override
  String get wnStatusDisabled => 'Feature is off';
  @override
  String get wnStatusConnecting => 'Establishing the game connection…';
  @override
  String get wnStatusWaitingGame =>
      'Waiting for the game connection; reconnect inside the game or enter the game.';
  @override
  String get wnStatusTransparentOnly =>
      'The current connection cannot be identified; forwarding normally.';
  @override
  String get wnStatusWaitingCoordinates =>
      'Game connection taken over; waiting for valid coordinates.';
  @override
  String wnStatusHolding(int? remaining) => remaining == null
      ? 'Weak network active'
      : 'Weak network active, releasing in ${remaining}s';
  @override
  String get wnStatusDetecting => 'Auto-detecting';
  @override
  String get wnOverlayOff => 'Auto weak network: off';
  @override
  String get wnOverlayWaitingGame => 'Auto weak network: waiting for the game';
  @override
  String get wnOverlayForwarding => 'Auto weak network: forwarding only';
  @override
  String get wnOverlayWaitingCoordinates =>
      'Auto weak network: waiting for valid coordinates';
  @override
  String get wnOverlayReleased => 'Weak network temporarily released';
  @override
  String get wnOverlayOn => 'Auto weak network: on';
  @override
  String wnOverlayActive(int elapsed, int maximum) =>
      'Auto weak network…${elapsed.clamp(0, maximum)}/${maximum}s';
  @override
  String get wnCoordinateStatusPrompt =>
      'Connect coordinates first so leaving the area can be confirmed automatically.';
  @override
  String get driverHelp =>
      'Could not load the network driver (error code 2).\n\n'
      'This tool uses WinDivert to handle the game\'s network traffic. Security software may flag WinDivert as a high-risk tool, causing the driver file to be quarantined or blocked from loading.\n\n'
      'Check the quarantine, protection history or "vulnerable driver blocklist" records of your security software, confirm that the WinDivert64.sys in this tool\'s directory is what was blocked, restore the file, and set that file or the tool\'s directory as an exemption (trust / exclude), then restart the client.\n\n'
      'The driver file is located in the tool\'s directory:\n'
      r'network\_internal\pydivert\windivert_dll\WinDivert64.sys'
      '\n\nTurning the switch off does not automatically restore a quarantined file. If the file is gone, set the exemption and extract the full tool again.\n\n'
      'If it still fails, provide the security software\'s block records and the client logs.';
  @override
  String get wnDriverError => 'The network helper reported an error';
  @override
  String get wnReleaseDone =>
      'Weak-network takeover reverted. Reconnect inside the game.';
  @override
  String wnCleanupUncertain(String error) =>
      'Could not confirm the weak-network cleanup finished. $error';
  @override
  String get wnSameHotkey => 'The two shortcuts cannot be the same';
  @override
  String get wnSwitchWindowBusy =>
      'Wait for the current connection operation to finish before switching the window.';
  @override
  String get wnHelperWindowsOnly => 'Weak network is currently Windows-only.';
  @override
  String get wnHelperMissing =>
      'The network helper is missing; use the complete Windows build directory.';
  @override
  String wnHelperStartConfirmTimeout(int pid) =>
      'The network helper did not finish its startup confirmation (PID=$pid). Check the administrator authorization and the security software\'s block records.';
  @override
  String get wnHelperNotElevated =>
      'The network helper did not confirm actual administrator permission; weak network was not enabled. Use the complete latest version and authorize again.';
  @override
  String get wnHelperStartFailed => 'The network helper failed to start';
  @override
  String get wnHelperExitNoUnload =>
      'The helper exited, but the driver unload was not confirmed. Restart the computer to finish the cleanup.';
  @override
  String get wnHelperDisconnected =>
      'The network helper disconnected; the game will reconnect.';
  @override
  String get wnHelperNotReady => 'The network helper is not ready yet';
  @override
  String get wnHelperUnloadIncomplete =>
      'The driver unload did not finish; please restart the computer.';
  @override
  String wnHelperElevationUnknown(int code) =>
      'Could not confirm the network helper\'s actual elevation (Windows error $code); weak network was not enabled.';
  @override
  String get wnHelperNotAdmin =>
      'The network helper does not have elevated administrator permission; weak network was not enabled.';
  @override
  String get wnHelperDenied =>
      'Administrator authorization was not granted; the network helper was not started.';
  @override
  String wnHelperStartFailedCode(int code) =>
      'The network helper failed to start (Windows error $code).';
  @override
  String get wnHelperNoProcessHandle =>
      'Could not obtain the network helper\'s process handle; weak network was not enabled.';
  @override
  String get wnHelperNoPid =>
      'Could not confirm the network helper\'s process identity; weak network was not enabled.';
  @override
  String wnHelperStatusQueryFailed(int pid) =>
      'Could not query the network helper status (PID=$pid).';
  @override
  String wnHelperExited(int pid, int exitCode) =>
      'The network helper exited (PID=$pid, exit code=$exitCode).';
  @override
  String get wnPositionPrompt =>
      'Connect coordinates first so leaving the area can be confirmed automatically.';
  @override
  String get wnFetchingHeights =>
      'Fetching the height range of the current area; weak network is kept until confirmed.';
  @override
  String get wnNoHeightLimits =>
      'Coordinates connected; the current area has no height limits.';
  @override
  String get wnConnectedAutoConfirm =>
      'Coordinates connected; leaving the area confirms automatically and restores the connection.';

  @override
  String get overlayWindowTitle => 'Zipliner Client · Coordinate window';
  @override
  String get overlayWindowExited => 'The coordinate window exited';
  @override
  String get overlayWindowStartFailed =>
      'The coordinate window failed to start';
  @override
  String overlayHotkeyUnavailable(String label) =>
      'Shortcut $label is unavailable; choose another key';
  @override
  String overlayOpenFailed(String error) =>
      'Could not open the coordinate window: $error';
  @override
  String overlayGameWindowNotFound(String name) =>
      'Could not find the $name window; the coordinate window stays clickable for now';
  @override
  String get overlaySectionTitle => 'Coordinate window';
  @override
  String overlaySectionFooter(String hotkey) =>
      'The coordinate window displays separately and the main window stays; press $hotkey to show or hide it.';
  @override
  String get showCoordinatesInOverlay =>
      'Show coordinates in the coordinate window';
  @override
  String get targetCoordinateTitle => 'Target coordinates';
  @override
  String get targetNotSet =>
      'Not set; once set, the coordinate window bottom shows the target and the 3D straight-line distance';
  @override
  String targetSet(String x, String y, String z) =>
      'X $x · Y $y · Z $z\nThe coordinate window bottom shows the 3D straight-line distance live';
  @override
  String get edit => 'Edit';
  @override
  String get setup => 'Set up';
  @override
  String get localRelayTitle => 'Local coordinate relay';
  @override
  String get relayOff =>
      'Off; once enabled, other local tools can fetch the coordinates';
  @override
  String relayPortInUse(int port) =>
      'Port $port is already used by another program; other tools cannot connect for now';
  @override
  String relayPortFailed(int port) =>
      'Port $port cannot be used; other tools cannot connect for now';
  @override
  String get hotkeyTitle => 'Shortcut';
  @override
  String get setHotkey => 'Set shortcut';
  @override
  String get gameWindowTitle => 'Game window';
  @override
  String get followGameWindow => 'Follow the game window';
  @override
  String get followGameWindowSubtitle =>
      'Make the coordinate window follow the selected game window';
  @override
  String get displayPositionTitle => 'Display position';
  @override
  String get offsetHorizontal => 'Horizontal offset';
  @override
  String get offsetVertical => 'Vertical offset';
  @override
  String switchWindowFailed(String error) =>
      'Failed to switch the window: $error';
  @override
  String get overlayHintTitle => 'How to use the coordinate window';
  @override
  String overlayHintBody(String hotkey) =>
      'Open a separate coordinate window while the main window stays available from the taskbar.\n\n'
      'Press $hotkey to show or hide the coordinate window.';
  @override
  String get overlayHintFollowSuffix =>
      '\n\n"Follow the game window" is on: the coordinate window sticks to the game window and the mouse can pass through.';
  @override
  String get overlayHintDragSuffix =>
      '\n\nYou can drag the window to adjust its position.';
  @override
  String get overlayViewConnecting => 'Connecting...';
  @override
  String get overlayCoordinatesLabel => 'Coordinates';
  @override
  String get overlayGameWindowNotFoundShort => 'Game window not found';
  @override
  String overlayHideHint(String hotkey) =>
      'Press $hotkey to hide the coordinate window';
  @override
  String get overlayTargetLabel => 'Target';
  @override
  String get overlayReturnMain => 'Back to main window';
  @override
  String get hotkeyCaptureUnsupported =>
      'This key is not supported; choose another (letters, numbers, F1–F24, arrow keys, etc.)';
  @override
  String get hotkeyCapturePrompt =>
      'Press a key to use as the coordinate window shortcut (no combinations)';
  @override
  String get relayEditorDescription =>
      'When enabled, as soon as this tool connects to Skland and starts receiving coordinates, it forwards the positioning messages verbatim to local tools connected to this address. Skland allows only one connection at a time; other tools should not connect to Skland directly.';
  @override
  String get relayAllowOthers => 'Allow other local tools to fetch coordinates';
  @override
  String get portLabel => 'Port';
  @override
  String get portRangeError => 'The port must be between 1024 and 65535';
  @override
  String get targetEditorDescription =>
      'Enter the in-game target position. After saving, the coordinate window continuously calculates the 3D straight-line distance from the current position to the target.';
  @override
  String get pasteCoordinates => 'Paste coordinates';
  @override
  String get clearTarget => 'Clear target';
  @override
  String get targetInvalid => 'X, Y and Z all need valid numbers';
  @override
  String get clipboardReadFailed => 'Could not read the clipboard';
  @override
  String get clipboardNoCoordinates =>
      'No recognizable three-axis coordinates in the clipboard';
  @override
  String get placementTop => 'Top';
  @override
  String get placementTopRight => 'Top right';
  @override
  String get placementRight => 'Right';
  @override
  String get placementBottomRight => 'Bottom right';
  @override
  String get placementBottom => 'Bottom';
  @override
  String get placementBottomLeft => 'Bottom left';
  @override
  String get placementLeft => 'Left';
  @override
  String get placementTopLeft => 'Top left';

  @override
  String get mapNamesWaiting => 'Waiting for the coordinate sync';
  @override
  String get mapLoadFailed =>
      'Could not load the map list; please refresh and retry.';
  @override
  String get heightsLoadFailed => 'Could not load the height configuration';
  @override
  String mapStatusErrorCached(String error) =>
      '$error; showing the previously loaded data';
  @override
  String get mapStatusRefreshingCached =>
      'Refreshing; showing the previously loaded data';
  @override
  String get mapStatusLoading => 'Loading the height configuration…';
  @override
  String get mapCached => 'Local cache';
  @override
  String mapCachedAt(String time) => 'Local cache · $time';
  @override
  String mapLoadedAt(String time) => 'Loaded · $time';
  @override
  String mapFetchedDate(int month, int day) => '$month/$day';
  @override
  String get heightNone => 'None';
  @override
  String get mapConfigTitle => 'Map names and height limits';
  @override
  String get refreshTooltip => 'Refresh';
  @override
  String get mapConfigDescription =>
      'Below the lower limit or above the upper limit is a restricted area; an unset limit shows "None". Both being "None" means no height limit. The existing local cache is used when the network is unavailable.';
  @override
  String get retryMapTooltip => 'Retry this map';
  @override
  String get noRegionConfig => 'No region configuration';
  @override
  String get noRegionLimits => 'No configuration';
  @override
  String regionLimits(String low, String high) => 'Lower: $low    Upper: $high';

  @override
  String get pickGameWindow => 'Choose the game window';
  @override
  String get refreshWindowList => 'Refresh the window list';
  @override
  String get pickGameWindowDescription =>
      'The chosen program is used for coordinate window following, window detection and weak network. Switching turns off the current weak network; you can re-enable it afterwards.';
  @override
  String get endfieldDefault => 'Endfield.exe (default)';
  @override
  String get noWindowsAvailable =>
      'No windows to choose from; open the target program and refresh.';
  @override
  String get folderOpenFailedCopied =>
      'Could not open the folder; the path was copied to the clipboard';
  @override
  String get folderOpenFailedManual =>
      'Could not open the folder; open it manually at the shown path';

  @override
  String get csrfTokenMissing => 'The server did not return a CSRF token';
  @override
  String get apiBadRequest => 'Invalid request parameters';
  @override
  String get apiUnauthorized => 'Not signed in or the session has expired';
  @override
  String get apiForbidden => 'You do not have permission to do that';
  @override
  String get apiNotFound => 'The requested content does not exist';
  @override
  String get apiConflict =>
      'The data was modified elsewhere; refresh and retry';
  @override
  String get apiEmailUnverified =>
      'The account has not finished email verification yet';
  @override
  String get apiTooManyRequests => 'Too many requests; please retry later';
  @override
  String get apiServerUnavailable =>
      'The server is temporarily unavailable; please retry later';
  @override
  String apiRequestFailed(int status) => 'Request failed ($status)';
  @override
  String get apiNetworkTimeout =>
      'Connecting to the server timed out; check the network';
  @override
  String get apiBadCertificate => 'Invalid server certificate';
  @override
  String get apiCancelled => 'Request cancelled';
  @override
  String get apiNetworkFailed =>
      'Could not connect to the server; check the network';
  @override
  String get skGenerateQrFailed => 'Could not generate the QR sign-in session';
  @override
  String get skScanStatusFailed => 'Could not get the QR status';
  @override
  String get skScanFailed => 'QR scan failed';
  @override
  String get skQrLoginFailed => 'QR sign-in failed';
  @override
  String get skEmailPasswordLoginFailed => 'Email and password sign-in failed';
  @override
  String get skSendCodeFailed => 'Failed to send the verification code';
  @override
  String get skPhoneCodeLoginFailed => 'Phone verification code sign-in failed';
  @override
  String skTokenInvalidOrExpired(String message) =>
      'Token invalid or expired ($message)';
  @override
  String get skGrantFailed => 'Could not get the authorization code';
  @override
  String get skCredentialFailed => 'Could not get the credential';
  @override
  String get skWebSocketTokenFailed => 'Could not get the WebSocket token';
  @override
  String get skMapInfoFailed => 'Could not get the Endfield map information';
  @override
  String get skAgreePolicyFailed =>
      'Could not accept the Endfield position policy';
  @override
  String get skNoEndfieldRoles => 'No Endfield roles found';
  @override
  String get skConnectionTimeout =>
      'Connecting to Skland timed out; check the network';
  @override
  String get skConnectionFailed =>
      'Could not connect to Skland; check the network';
  @override
  String skRequestFailed(int status) => 'Request failed: $status';
  @override
  String get skUnparseableResponse =>
      'Skland returned data that could not be parsed';
  @override
  String serverClosedConnection(String? code, String? message) => code == null
      ? 'Server closed the connection: ${message ?? 'no message'}'
      : 'Server closed the connection (code=$code): ${message ?? 'no message'}';
  @override
  String get invalidWebSocketMessage => 'Received an invalid WebSocket message';
  @override
  String get cannotConnectPositionService =>
      'Could not connect to the position service';
  @override
  String get noPositionFor30s => 'No position coordinates for 30 s';
  @override
  String get webSocketClosed => 'WebSocket closed';
  @override
  String get webSocketDisconnected => 'WebSocket disconnected';
}

/// 简体中文文案。
class AppStringsZh extends AppStrings {
  const AppStringsZh();

  @override
  String get cancel => '取消';
  @override
  String get save => '保存';
  @override
  String get close => '关闭';
  @override
  String get retry => '重试';
  @override
  String get gotIt => '知道了';
  @override
  String get notSet => '未设置';
  @override
  String seconds(int value) => '$value 秒';
  @override
  String autoReconnectIn(int seconds) => '$seconds 秒后自动重连';

  @override
  String get navCoordinates => '坐标';
  @override
  String get navWeakNetwork => '弱网';
  @override
  String get navSeam => '蹭缝';
  @override
  String get navSettings => '设置';
  @override
  String get driverLoadFailedTitle => '网络驱动加载失败';
  @override
  String get startupIncompleteTitle => '启动未完成';
  @override
  String get startingTitle => '正在启动…';
  @override
  String get startupFailedBody => '初始化失败，请重试。若仍无法启动，请提供客户端日志。';
  @override
  String get loadingConfigBody => '正在加载配置，请稍候。';
  @override
  String get errorWidgetBody => '这里出了点问题。请到“设置 → 复制诊断信息”，然后在项目主页反馈。';

  @override
  String diagnosticsSystem(String value) => '系统：$value';
  @override
  String diagnosticsLanguage(String value) => '语言：$value';
  @override
  String diagnosticsComponentLibrary(String value) => '组件库：$value';
  @override
  String diagnosticsAccounts(int accounts, int failed) =>
      '账号数：$accounts，登录失败：$failed';
  @override
  String diagnosticsStatus(String status, bool error) =>
      '状态：$status${error ? '（错误）' : ''}';
  @override
  String diagnosticsSource(String source, String phase, int revision) =>
      '定位来源：$source，阶段：$phase，更新序号：$revision';
  @override
  String diagnosticsLastCoordinate(String? receivedAt) =>
      '最近坐标：${receivedAt ?? '无实时坐标'}';
  @override
  String diagnosticsProblem(String title, String raw) => '问题：$title / $raw';
  @override
  String diagnosticsConnection(
    bool connected,
    String? mapId,
    bool hasPosition,
  ) => '已连接：$connected，地图：${mapId ?? '-'}，有坐标：$hasPosition';
  @override
  String diagnosticsRoleCount(int roles) => '角色数：$roles';
  @override
  String diagnosticsOverlay(bool active, bool follow, String? warning) =>
      '悬浮窗：${active ? '打开' : '关闭'}，跟随：$follow'
      '${warning == null ? '' : '，$warning'}';
  @override
  String diagnosticsDataDirectory(String path) => '数据目录：$path';
  @override
  String get diagnosticsRecentLogs => '最近日志：';

  @override
  String get accountTitleCloud => 'Zipliner 账号';
  @override
  String get accountTitleGuest => '本地游客';
  @override
  String get credentialSourceCloud => 'Zipliner 绑定账号';
  @override
  String get credentialSourceLocal => '本机账号';
  @override
  String get selectBoundAccountFirst => '请先选择绑定账号';
  @override
  String get accountSwitchedReconnect => '账号已切换，请重新连接';
  @override
  String get failedToGetDirectCredential => '未能获取绑定账号的本机凭据，请重新登录游戏账号';
  @override
  String get mergeDuplicateIdentity => '本机账号合并遇到重复标识，原凭据已保留。';
  @override
  String get localInitIncomplete => '本地账号初始化或迁移未完成。旧凭据已保留，请点击重试；不要清除应用数据。';
  @override
  String get ziplinerSessionExpired => 'Zipliner 登录已失效，请重新登录，或使用本地模式。';
  @override
  String get ziplinerUnavailableLocalStillWorks => 'Zipliner 暂时无法恢复，本机账号仍可使用。';
  @override
  String get loginIncomplete => '登录未完成，请检查网络后重试。';
  @override
  String get readRolesFailed => '暂时无法读取角色，请重试。';
  @override
  String get accountOperationIncomplete => '账号操作未完成，请重试。';
  @override
  String get ziplinerStateChanged => 'Zipliner 登录状态已变更，请重新打开绑定页面。';
  @override
  String get alreadyBoundOther => '该游戏账号已绑定至其他 Zipliner 账号。';
  @override
  String get gateIntro => '登录 Zipliner，同步绑定账号并与网站共享实时定位。也可以选择本地模式，凭据仅保存在本机。';
  @override
  String get fieldEmailOrUsername => '邮箱或用户名';
  @override
  String get fieldPassword => '密码';
  @override
  String get signInZipliner => '登录 Zipliner';
  @override
  String get useLocalMode => '使用本地模式';
  @override
  String get startingWait => '正在启动，请稍候…';
  @override
  String get retryLoadLocalProfile => '重试读取本地档案';
  @override
  String get exitingTitle => '正在退出…';
  @override
  String get exitingBody => '正在断开连接并清理网络资源，请稍候。';
  @override
  String get driverExitIncompleteTitle => '网络驱动未能完全退出';
  @override
  String driverExitIncompleteBody(String error) =>
      '弱网已停止，但驱动卸载未完成。请退出其他网络工具，必要时重启电脑完成清理。\n\n$error';
  @override
  String get stayInClient => '留在客户端';
  @override
  String get exitAndRebootLater => '退出并稍后重启电脑';

  @override
  String get accountManagerTitle => '账号管理';
  @override
  String get signOutZiplinerConfirmTitle => '退出 Zipliner 登录？';
  @override
  String get signOutZiplinerConfirmMessage =>
      '退出会停止当前定位，并清除这个 Zipliner 账号在本机保存的直连凭据。只是想切换定位账号时，可以使用「账号管理」。';
  @override
  String get signOut => '退出登录';
  @override
  String get serverReauthUnsupported => '服务器暂不支持此账号的安全重新登录，请更新后端后重试。';
  @override
  String get bindGameAccount => '绑定游戏账号';
  @override
  String get reloginGameAccount => '重新登录游戏账号';
  @override
  String get localSourceSwitchHint => '本机账号 · 点击切换至 Zipliner 绑定账号';
  @override
  String get cloudSourceSwitchHint => 'Zipliner 绑定账号 · 点击切换至本机账号';
  @override
  String get localGameAccountsTitle => '本机游戏账号';
  @override
  String get linkedGameAccountsTitle => '已绑定的游戏账号';
  @override
  String savedAccountsCount(int count) => '已保存 $count 个账号';
  @override
  String linkedAccountsCount(int count) => '已绑定 $count 个账号';
  @override
  String get refreshAccounts => '刷新账号';
  @override
  String get addLocalAccount => '添加本机账号';
  @override
  String get emptyLocalAccounts => '还没有本机账号，点击右上角添加。';
  @override
  String get emptyLinkedAccounts => '还没有绑定游戏账号，点击右上角绑定。';
  @override
  String get removeLocalAccountTitle => '移除本机账号';
  @override
  String get unlinkGameAccountTitle => '解除游戏账号绑定';
  @override
  String get unlinkGameAccountShort => '解除绑定';
  @override
  String removeLocalAccountMessage(String name) =>
      '确定移除“$name”？不会删除 Zipliner 网站上的绑定。';
  @override
  String unlinkGameAccountMessage(String name) =>
      '确定解除“$name”的绑定？网站上的绑定也会被移除，本机凭据不受影响。';
  @override
  String get confirmRemove => '确认移除';
  @override
  String get renameAccountTitle => '修改账号名称';
  @override
  String get accountRemovedTitle => '账号已移除';
  @override
  String get renameTooltip => '修改名称';
  @override
  String get localSavedLabel => '本机保存';
  @override
  String get ziplinerLinkedLabel => 'Zipliner 绑定';
  @override
  String get defaultGameAccountTitle => '默认游戏账号';
  @override
  String get defaultGameAccountHint => '未选择当前角色时，优先使用此账号。';
  @override
  String get defaultAccountBadge => '默认账号';
  @override
  String get setAsDefault => '设为默认';
  @override
  String get gameRolesTitle => '游戏角色';
  @override
  String get noGameRoles => '尚未找到游戏角色，请先在森空岛 / SKPort 中绑定。';
  @override
  String serverUid(String serverId, String uid) => '服务器 $serverId · UID $uid';
  @override
  String get currentRoleBadge => '当前角色';
  @override
  String get defaultRoleBadge => '默认角色';
  @override
  String get setAsAccountDefaultRole => '设为该账号默认角色';
  @override
  String get useThisRole => '使用此角色';
  @override
  String rolesCount(int count) => '$count 个角色';
  @override
  String get loginNeedsCheck => '登录状态需要检查';
  @override
  String get sklandName => '森空岛';

  @override
  String get methodQr => '扫码';
  @override
  String get methodCode => '验证码';
  @override
  String get loginDefaultTitle => '登录';
  @override
  String get loginFailed => '登录失败';
  @override
  String get loginMethodHint => '国服玩家推荐用森空岛 App 扫码登录；国际服玩家请选择“SKPort”。';
  @override
  String get bindHint => '账号将绑定到当前 Zipliner 账号，凭据加密保存在 Zipliner，用于共享实时定位。';
  @override
  String get localLoginHint =>
      '登录信息直接发送给鹰角 / 森空岛，账号凭据用系统加密只保存在本机，不会上传到任何第三方服务器。';
  @override
  String get reloginTitle => '重新登录';
  @override
  String get phoneInvalid => '请输入 11 位数字手机号';
  @override
  String get sendingCode => '正在发送验证码...';
  @override
  String get codeSent => '验证码已发送';
  @override
  String get sendCodeFailed => '发送验证码失败';
  @override
  String get codeInvalid => '请输入 6 位数字验证码';
  @override
  String get signingIn => '正在登录...';
  @override
  String get phoneCodeLoginFailed => '手机验证码登录失败';
  @override
  String get phoneField => '手机号';
  @override
  String get codeField => '验证码';
  @override
  String get sendCode => '发送验证码';
  @override
  String get qrGenerating => '正在生成二维码...';
  @override
  String get qrScanPrompt => '请使用森空岛扫码';
  @override
  String get qrLoginFailed => '扫码登录失败';
  @override
  String get qrWaitingScan => '等待扫码';
  @override
  String get qrWaitingConfirm => '等待确认';
  @override
  String get qrConfirmed => '已确认，正在登录…';
  @override
  String get qrStatusError => '扫码状态异常';
  @override
  String get qrPollRetry => '暂时无法查询扫码状态，正在重试…';
  @override
  String get qrInstruction => '打开森空岛 App，点首页左上角的“扫一扫”，扫描上面的二维码并在手机上确认。';
  @override
  String get refreshQrCode => '刷新二维码';
  @override
  String get emailRequired => '请输入邮箱';
  @override
  String get passwordRequired => '请输入密码';
  @override
  String get skportHint => 'SKPort 为国际服账号，使用 as.gryphline.com 登录。';
  @override
  String get emailField => '邮箱';
  @override
  String get showPassword => '显示密码';
  @override
  String get hidePassword => '隐藏密码';
  @override
  String get emailPasswordLoginFailed => '邮箱密码登录失败';
  @override
  String get loginSuccess => '登录成功';
  @override
  String get reloginSuccess => '重新登录成功';
  @override
  String get wrongRegion => '请登录原账号所在的区服。';
  @override
  String get reloginMismatch => '无法确认登录的是原账号，原凭据未更改。请使用原账号登录，或在账号管理中新增账号。';
  @override
  String get reloginIdentityUnknown => '无法确认账号身份，原凭据未更改。';

  @override
  String get guestProfileCorrupted => '本地游客档案格式不正确，旧凭据未被删除。';
  @override
  String get guestCredentialInvalid => '本地游客凭据校验失败，旧凭据未被删除。';
  @override
  String get legacyDataUnreadable => '旧账号数据无法读取，迁移已停止，未覆盖凭据。';
  @override
  String get legacyDataInvalid => '旧账号数据校验失败，迁移已停止。';
  @override
  String get migrationUnconfirmed => '本地账号迁移写入未能确认，请重试；旧凭据仍保留。';
  @override
  String get guestProfileMissing => '本地游客档案丢失，请勿清除应用数据。';
  @override
  String get localSaveUnconfirmed => '本地档案保存未能确认，请重试。';
  @override
  String get localAccountMissing => '本机账号不存在';
  @override
  String get tokenEmpty => 'token 为空';
  @override
  String get credentialEmpty => '账号凭据为空';

  @override
  String get openEndfieldPrompt => '请打开终末地游戏';
  @override
  String openGameWindowPrompt(String name) => '请打开所选游戏窗口（$name）';
  @override
  String get sourceDirect => '森空岛直连';
  @override
  String get sourceShared => 'Zipliner 共享定位';
  @override
  String get statusDisconnected => '未连接';
  @override
  String get statusReconnecting => '正在自动重连...';
  @override
  String get statusConnecting => '正在连接...';
  @override
  String get bindRolesFirst => '请先在账号管理中绑定游戏账号和角色';
  @override
  String get statusNotLoggedIn => '未登录';
  @override
  String get warningLoginRequired => '登录后才能连接坐标同步';
  @override
  String get noEndfieldRoles => '未找到终末地角色';
  @override
  String get warningSomeAccountsFailed => '部分账号登录失败，请在账号管理中重新登录';
  @override
  String get policyRequiredMessage => '需要同意森空岛位置同步政策';
  @override
  String statusConnectedWaiting(String role) => '已连接：$role，等待坐标...';
  @override
  String get authRefreshMessage => '定位服务鉴权中断，正在刷新连接凭证';
  @override
  String get roleMissingLocalCredential => '当前角色使用 Zipliner 定位，未在本机保存森空岛凭据。';
  @override
  String get connectionFailed => '连接失败';
  @override
  String get statusGameDetected => '已检测到终末地游戏，等待启动完成';
  @override
  String get statusPositionUpdated => '坐标已更新';
  @override
  String get loadFailed => '加载失败';
  @override
  String get statusDisconnectedMessage => '已断开';
  @override
  String get copyCoordinates => '复制坐标';
  @override
  String get coordinatesCopied => '已复制坐标';
  @override
  String get copyCoordinatesFailed => '无法复制坐标';
  @override
  String get switchRole => '切换角色';
  @override
  String roleWithServer(String name, String serverId) => '$name（服务器 $serverId）';
  @override
  String get agreePolicyTitle => '同意位置同步政策';
  @override
  String get agreePolicyMessage =>
      '森空岛地图的“位置同步”需要角色同意相关政策后才会下发坐标。确认后将以当前角色调用森空岛的同意接口，'
      '效果等同于在森空岛地图工具中打开“位置同步”。';
  @override
  String get agreeAndConnect => '同意并连接';
  @override
  String get fixLogin => '登录';
  @override
  String get fixRelogin => '重新登录';
  @override
  String get fixReconnect => '重新连接';
  @override
  String get sectionStatus => '状态';
  @override
  String get syncedToWebsite => '已同步至 Zipliner 网页端';
  @override
  String get sectionRoles => '角色';
  @override
  String get notSelected => '未选择';
  @override
  String roleServerLine(String name, String serverId) =>
      '$name · 服务器 $serverId';
  @override
  String get sectionMap => '地图';
  @override
  String updateBannerText(String version) =>
      '发现新版本 $version，下载后解压覆盖旧文件即可，账号和设置都会保留。';
  @override
  String get goDownload => '去下载';
  @override
  String get welcomeTitle => '欢迎使用Zipliner Client';
  @override
  String get welcomeStep1Cloud => '绑定游戏账号';
  @override
  String get welcomeStep1Local => '登录森空岛账号';
  @override
  String get welcomeStep1Detail => '推荐用森空岛 App 扫码，国际服选 SKPort。';
  @override
  String get welcomeStep2 => '打开位置同步';
  @override
  String get welcomeStep2Detail => '工具会检测并提示你一键开启，也可以在森空岛地图工具右下角打开。';
  @override
  String get welcomeStep3 => '进入游戏';
  @override
  String get welcomeStep3Detail => '登录对应角色后坐标会自动显示，断线会自动重连。';
  @override
  String get helpButton => '使用帮助';

  @override
  String get feSessionTakenOver => '定位连接已被其他会话接管';
  @override
  String get feSessionTakenOverHint => '请关闭有冲突的实时位置连接，再手动重新连接。';
  @override
  String get feSessionTakenOverTitle => '定位连接被服务端断开';
  @override
  String get feSessionTakenOverLongHint =>
      '同一角色的定位可能已被其他会话接管。请关闭有冲突的实时位置连接，再手动重新连接。';
  @override
  String get feConnectionClosedByServer => '定位服务关闭了连接';
  @override
  String get feNoMessage => '无消息';
  @override
  String get feConfirmLoggedInHint => '请确认已登录当前游戏角色，工具会自动重试。';
  @override
  String get feReconnectOrReloginHint => '请重新连接重试；若仍失败，可在账号管理中重新登录游戏账号。';
  @override
  String get feNoEndfieldRolesTitle => '这个账号下没有终末地角色';
  @override
  String get feNoEndfieldRolesHint => '请先在森空岛 App 里绑定终末地角色，然后点“重新连接”。';
  @override
  String get fePolicyTitle => '需要同意森空岛的位置同步政策';
  @override
  String get fePolicyHint =>
      '森空岛要求同意相关政策后才会下发坐标。点下面的按钮即可一键同意，效果与在森空岛地图工具里打开“位置同步”相同。';
  @override
  String get feLoginExpiredTitle => '登录已失效';
  @override
  String get feLoginExpiredHint => '森空岛的登录会过期，或在别处修改密码后失效。请到“账号管理”里重新登录这个账号。';
  @override
  String get feNoCoordinatesTitle => '没有收到坐标';
  @override
  String get feNoCoordinatesHint =>
      '请先进入游戏并登录这个角色；如果已经在游戏里，请到森空岛 App 的地图工具确认“位置同步”已打开。工具会自动重试。';
  @override
  String get feNetworkTitle => '网络连接失败';
  @override
  String get feNetworkHint => '请检查电脑或手机的网络，工具会自动重试。';
  @override
  String get feConnectionInterrupted => '连接中断';
  @override
  String get feConnectionInterruptedHint => '正在自动重连。';

  @override
  String get seamMarkManual => '手动打点';
  @override
  String get seamHorizontalRangeSplit => '自动 · XZ 波动';
  @override
  String get chartHeight => '高度';
  @override
  String get chartHeightAxis => '高度（米）';
  @override
  String get chartSpeedLabel => '近 1 分钟均速';
  @override
  String get chartSpeedAxis => '速度（米/秒）';
  @override
  String get waitingSpeedData => '等待速度数据';
  @override
  String get effectiveTime => '有效时间';
  @override
  String get targetHeightTitle => '目标高度';
  @override
  String get recordControlTitle => '记录控制';
  @override
  String get recordControlFooter => '高度连续 5 秒不变时暂停计时。';
  @override
  String get seamRecordTitle => '蹭缝记录';
  @override
  String get start => '开始';
  @override
  String get end => '结束';
  @override
  String get currentHeightTitle => '当前高度（Y）';
  @override
  String get targetHeightSubtitle => '用于估算剩余高度和时间';
  @override
  String get markHeightTitle => '标记当前高度';
  @override
  String get markHeightSubtitle => '在曲线上加一点，并分段统计';
  @override
  String get markPoint => '打点';
  @override
  String get chartSectionTitle => '记录曲线';
  @override
  String get liveStatsTitle => '实时统计';
  @override
  String get resultTitle => '记录结果';
  @override
  String get segmentsTitle => '分段记录';
  @override
  String segmentLabel(int index) => '第 ${index + 1} 段';
  @override
  String get invalidHeight => '请输入有效的高度';
  @override
  String get clearTargetHint => '留空则清除目标';
  @override
  String get seamStatusReady => '可以开始记录';
  @override
  String get seamStatusConnectFirst => '请先在「坐标」页连接角色';
  @override
  String seamStatusStartIn(int seconds) => '$seconds 秒后开始记录';
  @override
  String get seamStatusWaiting => '等待实时坐标';
  @override
  String get seamStatusResting => '休息中';
  @override
  String get seamStatusRecording => '记录中';
  @override
  String get metricStartHeight => '起始高度';
  @override
  String get metricEndHeight => '结束高度';
  @override
  String get metricRemainingHeight => '剩余高度';
  @override
  String get metricEta => '预计剩余时间';
  @override
  String get metricEffectiveDuration => '有效时长';
  @override
  String get metricRecentSpeed => '近 1 分钟均速';
  @override
  String get metricAverageSpeed => '全程均速';
  @override
  String formatHeight(double value) => '${value.toStringAsFixed(3)} 米';
  @override
  String formatSpeed(double? value) =>
      value == null ? '— 米/秒' : '${seamSpeedText(value)} 米/秒';
  @override
  String readoutRemainingHeight(String height) => '剩余高度 $height';
  @override
  String readoutRecentSpeed(String speed) => '近 1 分钟均速 $speed';
  @override
  String readoutAverageSpeed(String speed) => '全程均速 $speed';
  @override
  String get seamOverlayTitle => '在悬浮窗显示蹭缝';
  @override
  String get seamOverlaySubtitle => '记录中在悬浮窗坐标下方显示蹭缝进度';
  @override
  String get seamStoppedFalling => '检测到掉落，停止蹭缝';
  @override
  String get seamStoppedJumping => '检测到跳跃，停止蹭缝';
  @override
  String get metricStopReason => '停止原因';
  @override
  String get chartSeam => '岩缝属性';
  @override
  String get chartSeamAxis => '角度（°）';
  @override
  String get chartFaceSlopeLeft => '左面坡度';
  @override
  String get chartFaceSlopeRight => '右面坡度';
  @override
  String get chartSeamDihedralAngle => '岩缝二面角';
  @override
  String get chartSeamPlanViewAngle => '岩缝俯视角';
  @override
  String get chartSeamGradient => '岩缝坡度';
  @override
  String get chartWallSlope => '岩壁坡度';
  @override
  String get chartClimbSlopeEstimate => '爬升方向坡度估计';
  @override
  String get chartSeamWaiting => '暂无岩缝属性数据';
  @override
  String get seamAngleExplanation =>
      '岩缝二面角与俯视角都是开口角的补角（180° − 开口角），数值越大缝越深；'
      '二面角按两面完整法向量计算，俯视角按水平截面开口角计算，轴线竖直时两者相等。';
  @override
  String get exportCoordinates => '导出坐标数据';
  @override
  String get importCoordinates => '导入坐标数据';
  @override
  String get exportData => '导出';
  @override
  String get importData => '导入';
  @override
  String get seamExportDone => '坐标数据已导出';
  @override
  String seamExportFailed(String error) => '导出失败：$error';
  @override
  String get seamImportDone => '坐标数据已导入';
  @override
  String get seamImportReplaceWarning => '导入会替换当前蹭缝记录，未导出的数据将丢失。继续导入吗？';
  @override
  String seamImportFailed(String error) => '导入失败：$error';
  @override
  String get seamImportInvalid => '不是有效的坐标数据文件';

  @override
  String get upToDate => '已是最新版本';
  @override
  String upToDateWithVersion(String version) => '已是最新版本（$version）';
  @override
  String get updateInstructionsAndroid => '下载并打开 APK，按系统提示更新。';
  @override
  String get updateInstructionsWindows => '退出客户端后，将 Windows 压缩包解压到原程序目录。';
  @override
  String get updateInstructionsLinux => '退出客户端后，解压 Linux 压缩包并运行新版客户端。';
  @override
  String get updateInstructionsOther => '打开发布页查看可用的安装包。';
  @override
  String newVersionTitle(String version) => '发现新版本 $version';
  @override
  String newVersionMessage(String currentVersion, String instructions) =>
      '当前版本 $currentVersion。$instructions';
  @override
  String get openReleasesPage => '打开发布页';
  @override
  String get downloadPackage => '下载安装包';
  @override
  String get later => '以后再说';
  @override
  String get cannotOpenLinkTitle => '无法打开下载链接';
  @override
  String get cannotOpenLinkMessage => '可复制链接后在浏览器中打开。';
  @override
  String get copyLink => '复制链接';
  @override
  String get linkCopied => '已复制下载链接';
  @override
  String get downloadLinkTitle => '下载链接';
  @override
  String get checkerNoReleases => '还没有发布版本';
  @override
  String checkerCheckFailedWithStatus(int status) => '检查更新失败（$status）';
  @override
  String get checkerNoStable => '没有可用的正式版本';
  @override
  String checkerNewVersion(String tag) => '发现新版本 $tag';
  @override
  String get checkerCheckFailedNetwork => '检查更新失败，请检查网络';
  @override
  String get settingsOverlaySection => '悬浮窗';
  @override
  String get settingsOverlayFooter => '外观跟随应用主题；在坐标页打开独立窗口，快捷键控制显示或隐藏。';
  @override
  String get overlaySize => '悬浮窗大小';
  @override
  String get sizeSmall => '小';
  @override
  String get sizeMedium => '中';
  @override
  String get sizeLarge => '大';
  @override
  String get decimalsSetting => '小数位数';
  @override
  String get decimalsInteger => '整数';
  @override
  String decimalsDigits(int count) => '$count 位';
  @override
  String get settingsCoordinatesSection => '坐标';
  @override
  String get keepScreenOn => '连接时保持屏幕常亮';
  @override
  String get keepScreenOnSubtitle => '把手机放在旁边看坐标时不会自动锁屏';
  @override
  String get helpAndAbout => '帮助与关于';
  @override
  String get helpAndAboutFooter =>
      'Zipliner 模式支持共享实时定位；本地模式直接连接森空岛 / SKPort。本软件以 GPL-3.0 协议开源。';
  @override
  String get mapNamesAndHeights => '地图名称与高度配置';
  @override
  String get checkForUpdates => '检查更新';
  @override
  String currentVersion(String version) => '当前版本 $version';
  @override
  String get openDataFolder => '打开数据文件夹';
  @override
  String get copyDiagnostics => '复制诊断信息';
  @override
  String get copyDiagnosticsSubtitle => '反馈问题时附上，不包含账号凭据';
  @override
  String get diagnosticsCopied => '诊断信息已复制';
  @override
  String get reportIssue => '反馈问题';
  @override
  String get projectHomepage => '项目主页';
  @override
  String get versionLabel => '版本';

  @override
  String get helpTitle => '使用帮助';
  @override
  String get helpSectionQuickStart => '快速开始';
  @override
  String get helpSectionFaq => '常见问题';
  @override
  String get helpSectionMore => '还有问题？';
  @override
  String get submitIssue => '提交问题';
  @override
  String get faqStep1Title => '第 1 步：选择账号模式';
  @override
  String get faqStep1Body =>
      '登录 Zipliner 后可管理网站上的绑定账号，并与网站共享实时位置。也可使用本地模式，在本机登录森空岛 / SKPort。旧版账号会自动迁入本地游客档案。';
  @override
  String get faqStep2Title => '第 2 步：打开位置同步';
  @override
  String get faqStep2Body =>
      '森空岛只会给打开了“位置同步”的角色下发坐标。工具检测到没有打开时会提示你，点“同意并连接”即可一键开启；'
      '也可以在森空岛 App → 终末地 → 地图工具，右下角打开“位置同步”。';
  @override
  String get faqStep3Title => '第 3 步：进入游戏';
  @override
  String get faqStep3Body => '进入游戏并登录对应角色，坐标会自动出现。角色不在线时工具会每隔一会儿自动重试，不用手动操作。';
  @override
  String get faqNoCoordinatesTitle => '一直显示“没有收到坐标”怎么办？';
  @override
  String get faqNoCoordinatesBody =>
      '1. 确认已经进入游戏，并且登录的是上面“角色”一栏里的那个角色；\n'
      '2. 打开森空岛 App 的地图工具，确认能看到自己的位置；\n'
      '3. 有多个角色时，点“角色”一栏切换到正确的角色。';
  @override
  String get faqLoginExpiredTitle => '提示“登录已失效”怎么办？';
  @override
  String get faqLoginExpiredBody =>
      '森空岛的登录会过期，修改密码后也会失效。打开“账号管理”，在对应账号上点“重新登录”即可，其他设置不会丢失。';
  @override
  String get faqCoordinateWindowTitle => '悬浮窗怎么用？';
  @override
  String get faqCoordinateWindowBody =>
      '在“悬浮窗”里点“打开”，会打开独立的悬浮窗，主界面仍保留在任务栏。默认按 F12 显示或隐藏悬浮窗；未跟随游戏时可以拖动悬浮窗调整位置。';
  @override
  String get faqFollowTitle => '“跟随游戏窗口”是什么？';
  @override
  String get faqFollowBody =>
      '开启后悬浮窗会贴在游戏窗口的指定位置，背景透明、鼠标可以穿透，不会挡住游戏操作。'
      '此时只能用快捷键回到主界面；如果没有找到游戏窗口，悬浮窗会保持可点击。\n'
      '该功能只读取 endfield.exe 的窗口位置，不读取游戏内存、不注入、不向游戏发送任何输入。';
  @override
  String get faqHotkeyTitle => '快捷键按了没反应？';
  @override
  String get faqHotkeyBody =>
      '换一个不常用的键（例如 F10、F12、Insert）试试；如果还是不行，可以尝试右键本工具“以管理员身份运行”。';
  @override
  String get faqSafetyTitle => '会不会盗号 / 被封？';
  @override
  String get faqSafetyBody =>
      '本地游客与本机直连凭据使用系统安全存储，不会自动上传。Zipliner 模式的账号绑定保存在 Zipliner 后端，实时位置通过其定位服务共享。'
      '弱网功能有独立的风险提示，请确认后再使用。源码以 GPL-3.0 协议开源，可以自行查看。';
  @override
  String get faqOtherToolsTitle => '其他本机工具怎么拿到坐标？';
  @override
  String get faqOtherToolsBody =>
      '森空岛同一时间只允许一个连接。在“悬浮窗 → 本地坐标转发”里打开开关，让其他工具连接 ws://127.0.0.1:17500（端口可以改）。\n'
      '连接后不用登录，也不用发心跳，收到的就是森空岛的坐标消息原文，而且只有坐标消息。\n'
      '本工具连上森空岛并收到坐标后，这个地址才可以用；本工具断开时连接也会断开，其他工具需要自己重新连接。\n'
      '提示“端口已被其他程序占用”时，换一个端口即可。';
  @override
  String get faqSmartScreenTitle => 'Windows 提示“已保护你的电脑”？';
  @override
  String get faqSmartScreenBody =>
      '本工具没有购买代码签名证书，Windows 会拦截未签名的程序。点“更多信息”→“仍要运行”即可。';
  @override
  String get faqCrashTitle => '打不开、闪退或者有其他问题？';
  @override
  String get faqCrashBody =>
      '到“设置 → 复制诊断信息”，然后在项目主页提交问题（Issue）并粘贴进去。诊断信息不包含账号凭据。';

  @override
  String get wnMaximumTitle => '最大弱网时长';
  @override
  String get wnToggleHotkeyTitle => '开启／关闭快捷键';
  @override
  String get wnReleaseHotkeyTitle => '暂时解除弱网快捷键';
  @override
  String get wnHotkeyUsedByOverlay => '该按键已用于悬浮窗，请换一个按键';
  @override
  String get wnHotkeyUsedByWeakNetwork => '该按键已用于弱网，请换一个按键';
  @override
  String get wnSectionTitle => '弱网控制';
  @override
  String get wnSectionFooterSupported =>
      '可提前开启。收到有效坐标后才开始自动弱网。首次开启需要确认风险提示并允许管理员权限。';
  @override
  String get wnSectionFooterUnsupported =>
      '当前平台仅提供坐标等功能，弱网控制需要在 Windows 电脑上使用。';
  @override
  String get wnEnableTitle => '开启功能';
  @override
  String get wnReleaseTitle => '暂时解除弱网';
  @override
  String get wnReleaseSubtitle => '暂时恢复游戏连接，随后继续检测。';
  @override
  String get wnMaximumSubtitle => '10–30 秒。受游戏客户端限制，无法在区域内停留超过约 30 秒。';
  @override
  String get wnHowToConnect => '如何连接游戏';
  @override
  String get wnHowToConnectBody =>
      '开启弱网后进入游戏。若已在游戏中，可回到登录界面重新登录，或断开电脑网络后再重新连接。';
  @override
  String get wnShowOverlayTitle => '在悬浮窗显示弱网状态';
  @override
  String get wnHotkeysSection => '设置快捷键';
  @override
  String get wnToggleFeature => '开启／关闭功能';
  @override
  String get wnCaptureHint =>
      '继续按下字母、数字、Tab、F1–F24 等按键，可搭配 Ctrl / Alt / Shift。';
  @override
  String get wnCapturePrompt => '请按下要使用的快捷键组合';
  @override
  String get riskDialogTitle => '弱网功能风险提示';
  @override
  String get riskBody1 => '本弱网工具专用于邪道滑索需要弱网的场景，需要';
  @override
  String get riskBoldAdmin => '管理员权限';
  @override
  String get riskBody2 => '，会捕获游戏网络流量，并对游戏网络通信进行延迟处理。';
  @override
  String get riskWarning1 => '严禁在公开视频网站上炫耀，甚至贴脸官方。';
  @override
  String get riskBody3 => '\n\n开启弱网后，会根据网络流量和当前坐标';
  @override
  String get riskBoldAuto => '自动识别';
  @override
  String get riskBody4 => '。由于该工具并不能精确判断何时进入区域，为避免游戏过程中频繁出现弱网和断连，请';
  @override
  String get riskBoldOff => '确保在常规游戏期间关闭该功能';
  @override
  String get riskBody5 => '，并在错误判断时及时解除弱网。\n\n弱网操作';
  @override
  String get riskWarning2 => '存在风险';
  @override
  String get riskBody6 => '，可能造成延迟、断线重连或游戏状态异常。目前使用NetLimiter在内的弱网工具从未收到处罚，但';
  @override
  String get riskBoldNoOfficial => '不代表官方许可，也不能保证今后绝对安全。';
  @override
  String get riskBoldDecide => '请在知悉风险后决定是否继续。';
  @override
  String get riskAcknowledge => '我已知悉，继续使用';
  @override
  String riskAcknowledgeCountdown(int seconds) => '我已知悉，继续使用（$seconds 秒）';
  @override
  String get wnStatusUnsupported => '弱网功能目前仅支持 Windows';
  @override
  String get wnStatusRestoring => '正在关闭弱网并确认网络接管已撤销…';
  @override
  String get wnStatusPreparingHotkey => '正在准备快捷键，请允许管理员权限';
  @override
  String get wnStatusDisabled => '功能已关闭';
  @override
  String get wnStatusConnecting => '正在建立游戏连接…';
  @override
  String get wnStatusWaitingGame => '等待游戏连接，请在游戏内重新连接或进入游戏。';
  @override
  String get wnStatusTransparentOnly => '当前连接无法识别，正在正常转发。';
  @override
  String get wnStatusWaitingCoordinates => '已接管游戏连接，等待有效坐标。';
  @override
  String wnStatusHolding(int? remaining) =>
      remaining == null ? '自动弱网中' : '自动弱网中，$remaining 秒后暂时解除弱网';
  @override
  String get wnStatusDetecting => '自动检测中';
  @override
  String get wnOverlayOff => '自动弱网：关';
  @override
  String get wnOverlayWaitingGame => '自动弱网：等待游戏连接';
  @override
  String get wnOverlayForwarding => '自动弱网：仅转发';
  @override
  String get wnOverlayWaitingCoordinates => '自动弱网：等待有效坐标';
  @override
  String get wnOverlayReleased => '已暂时解除弱网';
  @override
  String get wnOverlayOn => '自动弱网：开';
  @override
  String wnOverlayActive(int elapsed, int maximum) =>
      '自动弱网中…${elapsed.clamp(0, maximum)}/$maximum秒';
  @override
  String get wnCoordinateStatusPrompt => '请先连接坐标，以便自动确认离开区域。';
  @override
  String get driverHelp =>
      '无法加载网络驱动（错误码 2）。\n\n'
      '本工具使用 WinDivert 处理游戏网络流量。WinDivert 可能被安全软件识别为高危工具，'
      '导致驱动文件被隔离或阻止加载。\n\n'
      '请查看安全软件的隔离区、保护历史或“漏洞驱动拦截”记录，'
      '确认拦截的是本工具目录中的 WinDivert64.sys 后，恢复该文件，'
      '并将该文件或本工具所在目录设置为豁免（信任／排除），再重新启动客户端。\n\n'
      '驱动文件位于本工具目录下：\n'
      r'network\_internal\pydivert\windivert_dll\WinDivert64.sys'
      '\n\n仅关闭拦截开关不会自动恢复已隔离的文件。若文件已丢失，设置豁免后请重新完整解压本工具。\n\n'
      '如果仍然失败，请提供安全软件拦截记录及客户端日志。';
  @override
  String get wnDriverError => '网络辅助程序发生错误';
  @override
  String get wnReleaseDone => '弱网接管已撤销。请在游戏内重新连接。';
  @override
  String wnCleanupUncertain(String error) => '无法确认弱网清理完成。$error';
  @override
  String get wnSameHotkey => '两个快捷键不能相同';
  @override
  String get wnSwitchWindowBusy => '请等待当前连接操作结束后再切换窗口。';
  @override
  String get wnHelperWindowsOnly => '弱网功能目前仅支持 Windows。';
  @override
  String get wnHelperMissing => '缺少网络辅助程序，请使用完整的 Windows 构建目录。';
  @override
  String wnHelperStartConfirmTimeout(int pid) =>
      '网络辅助程序未完成启动确认（PID=$pid）。请检查管理员授权和安全软件拦截记录。';
  @override
  String get wnHelperNotElevated =>
      '网络辅助程序未通过实际管理员权限确认，未开启弱网。请使用完整的最新版程序并重新授权。';
  @override
  String get wnHelperStartFailed => '网络辅助程序启动失败';
  @override
  String get wnHelperExitNoUnload => '辅助程序已退出，但未确认驱动卸载。请重启电脑完成清理。';
  @override
  String get wnHelperDisconnected => '网络辅助程序已断开，游戏将重新连接。';
  @override
  String get wnHelperNotReady => '网络辅助程序尚未就绪';
  @override
  String get wnHelperUnloadIncomplete => '驱动卸载未完成，请重启电脑。';
  @override
  String wnHelperElevationUnknown(int code) =>
      '无法确认网络辅助程序的实际提升权限（Windows错误码 $code），未开启弱网。';
  @override
  String get wnHelperNotAdmin => '网络辅助程序没有提升后的管理员权限，未开启弱网。';
  @override
  String get wnHelperDenied => '未允许管理员授权，网络辅助程序未启动。';
  @override
  String wnHelperStartFailedCode(int code) => '网络辅助程序启动失败（Windows错误码 $code）。';
  @override
  String get wnHelperNoProcessHandle => '未取得网络辅助程序的进程句柄，未开启弱网。';
  @override
  String get wnHelperNoPid => '无法确认网络辅助程序的进程身份，未开启弱网。';
  @override
  String wnHelperStatusQueryFailed(int pid) => '无法查询网络辅助程序状态（PID=$pid）。';
  @override
  String wnHelperExited(int pid, int exitCode) =>
      '网络辅助程序已退出（PID=$pid，退出码=$exitCode）。';
  @override
  String get wnPositionPrompt => '请先连接坐标，以便自动确认离开区域。';
  @override
  String get wnFetchingHeights => '正在获取当前区域的高度范围；确认前会保留弱网。';
  @override
  String get wnNoHeightLimits => '坐标已连接，当前区域没有高度限制。';
  @override
  String get wnConnectedAutoConfirm => '坐标已连接，离开区域后将自动确认并恢复连接。';

  @override
  String get overlayWindowTitle => 'Zipliner Client · 悬浮窗';
  @override
  String get overlayWindowExited => '悬浮窗已退出';
  @override
  String get overlayWindowStartFailed => '悬浮窗启动失败';
  @override
  String overlayHotkeyUnavailable(String label) => '快捷键 $label 不可用，请换一个按键';
  @override
  String overlayOpenFailed(String error) => '无法打开悬浮窗：$error';
  @override
  String overlayGameWindowNotFound(String name) => '未找到 $name 窗口，悬浮窗暂时保持可点击';
  @override
  String get overlaySectionTitle => '悬浮窗';
  @override
  String overlaySectionFooter(String hotkey) =>
      '悬浮窗独立显示，主界面始终保留；按 $hotkey 显示或隐藏悬浮窗。';
  @override
  String get showCoordinatesInOverlay => '在悬浮窗显示坐标';
  @override
  String get targetCoordinateTitle => '目标坐标';
  @override
  String get targetNotSet => '未设置；设置后悬浮窗底部会显示目标和三维直线距离';
  @override
  String targetSet(String x, String y, String z) =>
      'X $x · Y $y · Z $z\n悬浮窗底部实时显示三维直线距离';
  @override
  String get edit => '修改';
  @override
  String get setup => '设置';
  @override
  String get localRelayTitle => '本地坐标转发';
  @override
  String get relayOff => '未开启；开启后本机其他工具可以获取坐标';
  @override
  String relayPortInUse(int port) => '端口 $port 已被其他程序占用，其他工具暂时连不上';
  @override
  String relayPortFailed(int port) => '无法使用端口 $port，其他工具暂时连不上';
  @override
  String get hotkeyTitle => '快捷键';
  @override
  String get setHotkey => '设置快捷键';
  @override
  String get gameWindowTitle => '游戏窗口';
  @override
  String get followGameWindow => '跟随游戏窗口';
  @override
  String get followGameWindowSubtitle => '让悬浮窗跟随所选游戏窗口';
  @override
  String get displayPositionTitle => '显示位置';
  @override
  String get offsetHorizontal => '左右偏移';
  @override
  String get offsetVertical => '上下偏移';
  @override
  String switchWindowFailed(String error) => '切换窗口失败：$error';
  @override
  String get overlayHintTitle => '悬浮窗怎么用';
  @override
  String overlayHintBody(String hotkey) =>
      '打开独立的悬浮窗，主界面仍然保留，可从任务栏打开。\n\n'
      '按 $hotkey 显示或隐藏悬浮窗。';
  @override
  String get overlayHintFollowSuffix => '\n\n已开启“跟随游戏窗口”：悬浮窗会贴在游戏窗口上，鼠标可以穿透。';
  @override
  String get overlayHintDragSuffix => '\n\n可以拖动悬浮窗调整位置。';
  @override
  String get overlayViewConnecting => '正在连接...';
  @override
  String get overlayCoordinatesLabel => '坐标';
  @override
  String get overlayGameWindowNotFoundShort => '未找到游戏窗口';
  @override
  String overlayHideHint(String hotkey) => '按 $hotkey 隐藏悬浮窗';
  @override
  String get overlayTargetLabel => '目标';
  @override
  String get overlayReturnMain => '返回主界面';
  @override
  String get hotkeyCaptureUnsupported => '不支持该按键，请换一个（字母、数字、F1–F24、方向键等）';
  @override
  String get hotkeyCapturePrompt => '请按下一个键作为切换悬浮窗的快捷键（不支持组合键）';
  @override
  String get relayEditorDescription =>
      '开启后，本工具连上森空岛并开始接收坐标时，会把定位消息原样转给连接这个地址的本机工具。'
      '森空岛同一时间只允许一个连接，其他工具不要再直接连接森空岛。';
  @override
  String get relayAllowOthers => '允许本机其他工具获取坐标';
  @override
  String get portLabel => '端口';
  @override
  String get portRangeError => '端口需要在 1024 到 65535 之间';
  @override
  String get targetEditorDescription => '输入游戏内目标位置。保存后，悬浮窗会实时计算当前位置到目标的三维直线距离。';
  @override
  String get pasteCoordinates => '粘贴坐标';
  @override
  String get clearTarget => '清除目标';
  @override
  String get targetInvalid => 'X、Y、Z 都需要填写有效数字';
  @override
  String get clipboardReadFailed => '无法读取剪贴板';
  @override
  String get clipboardNoCoordinates => '剪贴板里没有可识别的三轴坐标';
  @override
  String get placementTop => '正上';
  @override
  String get placementTopRight => '右上';
  @override
  String get placementRight => '正右';
  @override
  String get placementBottomRight => '右下';
  @override
  String get placementBottom => '正下';
  @override
  String get placementBottomLeft => '左下';
  @override
  String get placementLeft => '正左';
  @override
  String get placementTopLeft => '左上';

  @override
  String get mapNamesWaiting => '等待坐标同步';
  @override
  String get mapLoadFailed => '未能读取地图列表，请刷新重试。';
  @override
  String get heightsLoadFailed => '未能读取高度配置';
  @override
  String mapStatusErrorCached(String error) => '$error，显示上次读取的数据';
  @override
  String get mapStatusRefreshingCached => '正在刷新，显示上次读取的数据';
  @override
  String get mapStatusLoading => '正在读取高度配置…';
  @override
  String get mapCached => '本机缓存';
  @override
  String mapCachedAt(String time) => '本机缓存 · $time';
  @override
  String mapLoadedAt(String time) => '已读取 · $time';
  @override
  String mapFetchedDate(int month, int day) => '$month月$day日';
  @override
  String get heightNone => '无';
  @override
  String get mapConfigTitle => '地图名称与高度配置';
  @override
  String get refreshTooltip => '刷新';
  @override
  String get mapConfigDescription =>
      '低于限低或高于限高为限制区；未设置的限低或限高显示“无”。两项均为“无”表示没有高度限制。网络不可用时使用已有本机缓存。';
  @override
  String get retryMapTooltip => '重试此地图';
  @override
  String get noRegionConfig => '暂无区域配置';
  @override
  String get noRegionLimits => '暂无配置';
  @override
  String regionLimits(String low, String high) => '限低：$low    限高：$high';

  @override
  String get pickGameWindow => '选择游戏窗口';
  @override
  String get refreshWindowList => '刷新窗口列表';
  @override
  String get pickGameWindowDescription =>
      '所选程序同时用于悬浮窗跟随、窗口检测和弱网。切换时会关闭当前弱网，之后可重新开启。';
  @override
  String get endfieldDefault => 'Endfield.exe（默认）';
  @override
  String get noWindowsAvailable => '暂无可选择的窗口，请先打开目标程序后刷新。';
  @override
  String get folderOpenFailedCopied => '无法打开文件夹，路径已复制到剪贴板';
  @override
  String get folderOpenFailedManual => '无法打开文件夹，请按所示路径手动打开';

  @override
  String get csrfTokenMissing => '服务器没有返回 CSRF 令牌';
  @override
  String get apiBadRequest => '请求参数有误';
  @override
  String get apiUnauthorized => '未登录或登录已过期';
  @override
  String get apiForbidden => '没有权限执行此操作';
  @override
  String get apiNotFound => '请求的内容不存在';
  @override
  String get apiConflict => '数据已被修改，请刷新后重试';
  @override
  String get apiEmailUnverified => '账号尚未完成邮箱验证';
  @override
  String get apiTooManyRequests => '请求过于频繁，请稍后再试';
  @override
  String get apiServerUnavailable => '服务器暂时不可用，请稍后再试';
  @override
  String apiRequestFailed(int status) => '请求失败（$status）';
  @override
  String get apiNetworkTimeout => '连接服务器超时，请检查网络';
  @override
  String get apiBadCertificate => '服务器证书无效';
  @override
  String get apiCancelled => '请求已取消';
  @override
  String get apiNetworkFailed => '无法连接到服务器，请检查网络';
  @override
  String get skGenerateQrFailed => '生成扫码登录失败';
  @override
  String get skScanStatusFailed => '获取扫码状态失败';
  @override
  String get skScanFailed => '扫码失败';
  @override
  String get skQrLoginFailed => '扫码登录失败';
  @override
  String get skEmailPasswordLoginFailed => '邮箱密码登录失败';
  @override
  String get skSendCodeFailed => '发送验证码失败';
  @override
  String get skPhoneCodeLoginFailed => '手机验证码登录失败';
  @override
  String skTokenInvalidOrExpired(String message) => 'token 无效或已过期（$message）';
  @override
  String get skGrantFailed => '获取授权码失败';
  @override
  String get skCredentialFailed => '获取凭证失败';
  @override
  String get skWebSocketTokenFailed => '获取 WebSocket token 失败';
  @override
  String get skMapInfoFailed => '获取终末地地图信息失败';
  @override
  String get skAgreePolicyFailed => '同意终末地位置协议失败';
  @override
  String get skNoEndfieldRoles => '未找到终末地角色';
  @override
  String get skConnectionTimeout => '连接森空岛超时，请检查网络';
  @override
  String get skConnectionFailed => '无法连接到森空岛，请检查网络';
  @override
  String skRequestFailed(int status) => '请求失败: $status';
  @override
  String get skUnparseableResponse => '森空岛返回了无法解析的数据';
  @override
  String serverClosedConnection(String? code, String? message) => code == null
      ? '服务器关闭连接：${message ?? '无消息'}'
      : '服务器关闭连接（code=$code）：${message ?? '无消息'}';
  @override
  String get invalidWebSocketMessage => '收到无效的 WebSocket 消息';
  @override
  String get cannotConnectPositionService => '无法连接到定位服务';
  @override
  String get noPositionFor30s => '30 秒未收到定位坐标';
  @override
  String get webSocketClosed => 'WebSocket 已关闭';
  @override
  String get webSocketDisconnected => 'WebSocket 连接已断开';
}

/// 按当前语言加载 [AppStrings]，优先使用 [overrides]。[TfApp] 会自动注册，
/// 一般无需直接使用。
class AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const AppStringsDelegate({this.overrides = const {}});

  /// 内置的语言文案。
  static const builtIn = <String, AppStrings>{
    'en': AppStringsEn(),
    'zh': AppStringsZh(),
  };

  /// 自定义文案，键为语言代码，例如 `{'ja': MyJapaneseStrings()}`。
  final Map<String, AppStrings> overrides;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<AppStrings> load(Locale locale) => SynchronousFuture(
    overrides[locale.languageCode] ??
        builtIn[locale.languageCode] ??
        // 与服务层 [appStringsForLocale] 同一口径：英文之外一律回退中文，
        // 界面与服务层不再各用一套回退策略。
        appStringsForLocale(locale.languageCode),
  );

  @override
  bool shouldReload(AppStringsDelegate old) =>
      !mapEquals(old.overrides, overrides);
}

/// 把框架的语言偏好（空串表示跟随系统）解析成应用文案。
///
/// 服务层在没有 `BuildContext` 时使用它；UI 层应优先使用 [AppStrings.of]。
AppStrings appStringsForLocale(String preference) {
  final code = preference.isNotEmpty
      ? preference
      : PlatformDispatcher.instance.locale.languageCode;
  return code == 'en' ? const AppStringsEn() : const AppStringsZh();
}

/// 应用支持的语言：中文在前。
///
/// 未匹配的系统语言（如 ja/fr）由 Flutter 默认解析
/// （[basicLocaleListResolution]）回退到第一个支持的语言——中文在前使
/// 该回退与服务层 [appStringsForLocale]「英文之外一律中文」同一口径，
/// 避免系统语言不受支持时界面英文而服务层中文的混搭。
const ziplinerSupportedLocales = <Locale>[Locale('zh'), Locale('en')];
