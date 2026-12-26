import '../../services/admin_config_service.dart';
import '../../widgets/admin_notice_overlay.dart';
import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../main.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../services/auth_service.dart';
import '../../services/chat_service.dart';
import '../../services/in_app_notification_service.dart';
import '../../services/push_gateway_service.dart';
import '../../services/local_push_notification_service.dart';
import '../../services/reels_service.dart';
import '../../services/user_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/discovery_logic.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';
import '../../widgets/feed_post_full_screen.dart';
import '../auth/auth_screen.dart';
import '../create/reel_story_studio_screen.dart';
import '../feed/feed_screen.dart';
import '../messages/activity_screen.dart';
import '../messages/chat_screen.dart';
import '../messages/messages_screen.dart';
import '../music/song_lab_screen.dart';
import '../profile/profile_screen.dart';
import '../profile/settings_screen.dart';
import '../reels/reels_screen.dart';
import '../search/search_screen.dart';

class EnnvoAppShell extends StatefulWidget {
  final EnnvoUser currentUser;
  final ThemeMode themeMode;
  final String navStyle;
  final bool dataSaver;
  final int initialTabIndex;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final ValueChanged<String> onNavStyleChanged;
  final ValueChanged<bool> onDataSaverChanged;
  final VoidCallback onSignedOut;
  final VoidCallback? onRequestAccount;
  final ValueChanged<EnnvoUser>? onAccountSwitched;

  const EnnvoAppShell({
    super.key,
    required this.currentUser,
    required this.themeMode,
    required this.navStyle,
    required this.dataSaver,
    this.initialTabIndex = 0,
    required this.onThemeModeChanged,
    required this.onNavStyleChanged,
    required this.onDataSaverChanged,
    required this.onSignedOut,
    this.onRequestAccount,
    this.onAccountSwitched,
  });

  @override
  State<EnnvoAppShell> createState() => _EnnvoAppShellState();
}

class _EnnvoAppShellState extends State<EnnvoAppShell> with RouteAware, WidgetsBindingObserver {
  // Exact Web Ennvo mobile order:
  // 0: Home (Reels), 1: Feed, (Create button in center), 2: Inbox, 3: Profile
  late int _tabIndex;
  int _reelsRefreshNonce = 0;
  DateTime? _lastHomeTapAt;
  final Set<int> _mountedTabs = {};
  bool _coveringRouteOpen = false;
  bool _appInBackground = false;
  bool _reelsCommentsOpen = false;
  VoidCallback? _closeReelsComments;
  int? _lastBackPressMs;
  late EnnvoUser _user;
  int _unreadMessages = 0;
  StreamSubscription<List<ChatConversation>>? _convSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _user = widget.currentUser;
    _tabIndex = isDemoSectionAllowed(_user, _sectionForTab(widget.initialTabIndex))
        ? widget.initialTabIndex.clamp(0, 3)
        : 0;
    _mountedTabs.add(_tabIndex);
    _convSub = ChatService.instance.subscribeConversations(_user.uid).listen((list) {
      var total = 0;
      for (final c in list) {
        total += c.unreadFor(_user.uid);
      }
      if (mounted && total != _unreadMessages) {
        setState(() => _unreadMessages = total);
      }
    });
    InAppNotificationService.instance.startForUser(_user);
    unawaited(AdminConfigService.instance.startListening());
    LocalPushNotificationService.instance.tappedPayload.addListener(_onLocalNotificationTapped);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTapped());
  }

  Future<void> _openActivityTarget({
    required String type,
    String targetType = '',
    String postId = '',
    String actorId = '',
    String actorName = '',
    String actorAvatar = '',
    String commentId = '',
    String parentId = '',
  }) async {
    final fallbackActor = EnnvoUser(
      uid: actorId,
      name: actorName.isNotEmpty ? actorName : 'Ennvo User',
      username: sanitizeUsername(actorName.isNotEmpty ? actorName : 'user'),
      email: '',
      avatar: actorAvatar,
    );
    final actor = actorId.isNotEmpty
        ? (UserService.instance.resolveLiveUser(actorId, fallback: fallbackActor) ?? fallbackActor)
        : fallbackActor;

    if (postId.isNotEmpty && !postId.startsWith('demo-')) {
      final post = await ReelsService.instance.fetchPostById(postId);
      if (!mounted) return;
      if (post != null) {
        final t = type.toLowerCase();
        final tt = targetType.toLowerCase();
        final isCommentTarget = t.contains('comment') ||
            (t.contains('reply') && !t.contains('repost')) ||
            tt.contains('comment') ||
            commentId.isNotEmpty;
        final isRepostTarget = t.contains('repost') || tt.contains('repost');
        if (post.type == 'reel') {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ReelsScreen(
                currentUser: _user,
                initialReels: [post],
                showBackButton: true,
                onOpenProfile: _openUserProfile,
                openCommentsOnLaunch: isCommentTarget,
                highlightCommentId: commentId.isNotEmpty ? commentId : null,
                highlightParentId: parentId.isNotEmpty ? parentId : null,
                openRepostSheetOnLaunch: isRepostTarget,
              ),
            ),
          );
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FeedPostFullScreenPage(
              post: post,
              currentUser: _user,
              followingIds: const {},
              onOpenProfile: _openUserProfile,
              autoOpenComments: isCommentTarget,
              highlightCommentId: commentId.isNotEmpty ? commentId : null,
              highlightParentId: parentId.isNotEmpty ? parentId : null,
            ),
          ),
        );
        return;
      }
    }

    if (actorId.isNotEmpty && type.toLowerCase().contains('follow')) {
      _openUserProfile(actor);
      return;
    }

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityScreen(
          currentUser: _user,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  Future<void> _onLocalNotificationTapped() async {
    final raw = LocalPushNotificationService.instance.tappedPayload.value;
    if (raw == null || raw.isEmpty || !mounted || _user.isDemo) return;
    LocalPushNotificationService.instance.clearTappedPayload();

    if (raw.startsWith('song:')) {
      final decoded = decodeSongNotificationPayload(raw);
      final songId = decoded['songId'] ?? '';
      final commentId = decoded['commentId'] ?? '';
      if (songId.isNotEmpty) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SongLabScreen(
              currentUser: _user,
              onOpenProfile: _openUserProfile,
              initialSongId: songId,
              openComments: commentId.isNotEmpty,
            ),
          ),
        );
      }
      return;
    }

    if (raw.startsWith('act:')) {
      final decoded = decodeActivityNotificationPayload(raw);
      await _openActivityTarget(
        type: decoded['type'] ?? '',
        targetType: decoded['targetType'] ?? '',
        postId: decoded['postId'] ?? '',
        actorId: decoded['actorId'] ?? '',
        actorName: decoded['actorName'] ?? '',
        actorAvatar: decoded['actorAvatar'] ?? '',
        commentId: decoded['commentId'] ?? '',
        parentId: decoded['parentId'] ?? '',
      );
      return;
    }

    if (raw.startsWith('call_accept:') || raw.startsWith('call:')) {
      final isAutoAccept = raw.startsWith('call_accept:');
      final stripped = isAutoAccept ? raw.substring('call_accept:'.length) : raw.substring('call:'.length);
      final parts = stripped.split('|');
      String decodeAt(int i) {
        if (i >= parts.length) return '';
        try {
          return Uri.decodeComponent(parts[i]);
        } catch (_) {
          return parts[i];
        }
      }

      final callId = decodeAt(0);
      final convId = decodeAt(1);
      final callerId = decodeAt(2);
      final callerName = decodeAt(3).isNotEmpty ? decodeAt(3) : 'Caller';
      final callerAvatar = decodeAt(4);
      final isVideo = decodeAt(5) == '1';

      if (isAutoAccept && callId.isNotEmpty && callerId.isNotEmpty) {
        final callSession = CallSession(
          id: callId,
          callerId: callerId,
          callerName: callerName,
          callerAvatar: callerAvatar,
          recipientId: _user.uid,
          status: 'accepted',
          isVideo: isVideo,
          conversationId: convId,
        );
        _acceptIncomingCall(callSession);
        return;
      }

      final incoming = InAppNotificationService.instance.activeIncomingCall.value;
      if (incoming != null) {
        _selectTab(2);
        return;
      }
      if (convId.isEmpty) {
        _selectTab(2);
        return;
      }
      final conv = InAppNotificationService.instance.conversationById(convId) ??
          await ChatService.instance.subscribeConversation(convId).first.catchError((_) => null);
      if (!mounted) return;
      if (conv != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChatScreen(
              currentUser: _user,
              conversation: conv,
              onOpenProfile: _openUserProfile,
            ),
          ),
        );
      } else {
        _selectTab(2);
      }
      return;
    }

    final strippedMsg = raw.startsWith('msg:') ? raw.substring('msg:'.length) : raw;
    final convId = strippedMsg.split('|').first.trim();
    if (convId.isEmpty) return;
    final conv = InAppNotificationService.instance.conversationById(convId) ??
        await ChatService.instance.subscribeConversation(convId).first.catchError((_) => null);
    if (!mounted) return;
    if (conv != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            currentUser: _user,
            conversation: conv,
            onOpenProfile: _openUserProfile,
          ),
        ),
      );
    } else {
      _selectTab(2);
    }
  }

  @override
  void didUpdateWidget(covariant EnnvoAppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentUser.uid != oldWidget.currentUser.uid) {
      _convSub?.cancel();
      _user = widget.currentUser;
      _unreadMessages = 0;
      _tabIndex = isDemoSectionAllowed(_user, _sectionForTab(widget.initialTabIndex))
          ? widget.initialTabIndex.clamp(0, 3)
          : 0;
      _mountedTabs
        ..clear()
        ..add(_tabIndex);
      _convSub = ChatService.instance.subscribeConversations(_user.uid).listen((list) {
        var total = 0;
        for (final c in list) {
          total += c.unreadFor(_user.uid);
        }
        if (mounted && total != _unreadMessages) {
          setState(() => _unreadMessages = total);
        }
      });
      InAppNotificationService.instance.startForUser(_user);
      WidgetsBinding.instance.addPostFrameCallback((_) => _onLocalNotificationTapped());
    } else if (widget.currentUser != oldWidget.currentUser) {
      _user = widget.currentUser;
    }
  }

  String _sectionForTab(int idx) => switch (idx) {
        0 => 'reels',
        1 => 'feed',
        2 => 'messages',
        3 => 'profile',
        _ => 'reels',
      };

  Future<void> _persistTabIndex(int idx) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('ennvo_last_tab_index_v1', idx);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final bg = state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    InAppNotificationService.instance.setAppInForeground(!bg);
    if (bg) {
      _persistTabIndex(_tabIndex);
      if (mounted && !_appInBackground) {
        setState(() => _appInBackground = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (mounted && _appInBackground) {
        setState(() => _appInBackground = false);
      }
      if (!_user.isDemo && _user.uid.isNotEmpty) {
        unawaited(ChatService.instance.refreshConversationsNow(_user.uid));
        unawaited(PushGatewayService.instance.registerForUser(_user.uid));
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) {
      ennvoRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    if (mounted && !_coveringRouteOpen) {
      setState(() => _coveringRouteOpen = true);
    }
  }

  @override
  void didPopNext() {
    if (mounted && _coveringRouteOpen) {
      setState(() => _coveringRouteOpen = false);
    }
  }

  @override
  void dispose() {
    LocalPushNotificationService.instance.tappedPayload.removeListener(_onLocalNotificationTapped);
    WidgetsBinding.instance.removeObserver(this);
    ennvoRouteObserver.unsubscribe(this);
    _convSub?.cancel();
    InAppNotificationService.instance.stop();
    super.dispose();
  }

  void _showDemoCreateAccountPrompt(String actionTitle) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.person_add_alt_1_rounded, color: EnnvoColors.primaryBlue, size: 28),
              ),
              const SizedBox(height: 14),
              Text(
                'Create an Ennvo Account',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              Text(
                'You are exploring in Demo Mode. Sign up or log in to $actionTitle.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13.5, color: Color(0xFF64748B), height: 1.4),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    if (widget.onRequestAccount != null) {
                      widget.onRequestAccount!();
                    } else {
                      widget.onSignedOut();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: EnnvoColors.royalBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Sign Up or Log In',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Keep Browsing Demo', style: TextStyle(color: Color(0xFF64748B))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectTab(int idx) {
    final section = _sectionForTab(idx);
    if (!isDemoSectionAllowed(_user, section)) {
      _showDemoCreateAccountPrompt(idx == 2 ? 'send messages and chat with friends' : 'view and manage your profile');
      return;
    }
    if (idx == 0 && _tabIndex == 0) {
      final now = DateTime.now();
      if (_lastHomeTapAt != null && now.difference(_lastHomeTapAt!) < const Duration(milliseconds: 520)) {
        _lastHomeTapAt = null;
        setState(() => _reelsRefreshNonce++);
        return;
      }
      _lastHomeTapAt = now;
      return;
    }
    if (idx != _tabIndex) {
      setState(() {
        _mountedTabs.add(idx);
        _tabIndex = idx;
      });
      _persistTabIndex(idx);
    }
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          currentUser: _user,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  void _openUserProfile(EnnvoUser target) {
    if (!isDemoSectionAllowed(_user, 'profile')) {
      _showDemoCreateAccountPrompt('view user profiles');
      return;
    }
    if (target.uid == _user.uid) {
      _selectTab(3);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          currentUser: _user,
          targetUser: target,
        ),
      ),
    );
  }

  void _openCreateModal() {
    if (!isDemoSectionAllowed(_user, 'create')) {
      _showDemoCreateAccountPrompt('create reels and stories');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReelStoryStudioScreen(
          currentUser: _user,
          initialMode: _tabIndex == 1 ? 'Story' : 'Reel',
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          currentUser: _user,
          themeMode: widget.themeMode,
          navStyle: widget.navStyle,
          dataSaver: widget.dataSaver,
          onThemeModeChanged: widget.onThemeModeChanged,
          onNavStyleChanged: widget.onNavStyleChanged,
          onDataSaverChanged: widget.onDataSaverChanged,
          onUserUpdated: (updated) {
            setState(() => _user = updated);
            InAppNotificationService.instance.startForUser(updated);
          },
          onSignOut: () async {
            InAppNotificationService.instance.stop(clearPushToken: true);
            await AuthService.instance.signOut();
            widget.onSignedOut();
          },
        ),
      ),
    );
  }

  void _handleInAppBannerTap(EnnvoInAppBanner banner) {
    InAppNotificationService.instance.dismiss();
    if (banner.kind == 'song' && (banner.songId ?? '').isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SongLabScreen(
            currentUser: _user,
            onOpenProfile: _openUserProfile,
            initialSongId: banner.songId,
            openComments: (banner.commentId ?? '').isNotEmpty,
          ),
        ),
      );
      return;
    }
    if (banner.kind == 'message' && banner.conversation != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            currentUser: _user,
            conversation: banner.conversation!,
            onOpenProfile: _openUserProfile,
          ),
        ),
      );
      return;
    }
    final act = banner.activity;
    if (act != null) {
      unawaited(
        _openActivityTarget(
          type: act.type,
          targetType: act.targetType,
          postId: act.postId ?? '',
          actorId: act.actorId,
          actorName: act.actorName,
          actorAvatar: act.actorAvatar,
          commentId: act.commentId ?? '',
          parentId: act.parentId ?? '',
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityScreen(
          currentUser: _user,
          onOpenProfile: _openUserProfile,
        ),
      ),
    );
  }

  void _declineIncomingCall(CallSession call) {
    InAppNotificationService.instance.dismissIncomingCall(call.id);
    unawaited(
      ChatService.instance.updateCallStatus(
        callId: call.id,
        calleeId: call.calleeId,
        status: 'rejected',
      ),
    );
  }

  void _acceptIncomingCall(CallSession call) {
    InAppNotificationService.instance.dismissIncomingCall(call.id);
    unawaited(
      ChatService.instance.updateCallStatus(
        callId: call.id,
        calleeId: call.calleeId,
        status: 'accepted',
      ),
    );
    final conv = ChatConversation(
      id: call.conversationId.isNotEmpty
          ? call.conversationId
          : 'direct_${([_user.uid, call.callerId]..sort()).join('_')}',
      participantIds: [_user.uid, call.callerId],
      participantNames: {
        _user.uid: _user.name,
        call.callerId: call.callerName,
      },
      participantAvatars: {
        _user.uid: _user.avatar,
        call.callerId: call.callerAvatar,
      },
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          currentUser: _user,
          conversation: conv,
          onOpenProfile: _openUserProfile,
          initialIncomingCall: call,
        ),
      ),
    );
  }

  void _handleSystemBack() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final action = resolveBackNavigationAction(
      currentTabIndex: _tabIndex,
      reelsCommentsOpen: _reelsCommentsOpen,
      nowMs: nowMs,
      lastBackPressMs: _lastBackPressMs,
    );

    switch (action) {
      case BackNavigationAction.closeComments:
        _closeReelsComments?.call();
        return;
      case BackNavigationAction.goHome:
        _lastBackPressMs = null;
        _selectTab(0);
        return;
      case BackNavigationAction.warnExit:
        _lastBackPressMs = nowMs;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Press back again to exit Ennvo'),
              duration: Duration(milliseconds: 1800),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      case BackNavigationAction.exitApp:
        SystemNavigator.pop();
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isReels = _tabIndex == 0;
    final isDarkNav = isReels || Theme.of(context).brightness == Brightness.dark;
    final isGlass = widget.navStyle == 'glass';
    final hideBottomNav = isReels && _reelsCommentsOpen;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleSystemBack();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: ennvoSystemOverlayStyle(isDarkSurface: isDarkNav),
        child: Scaffold(
          resizeToAvoidBottomInset: !isReels,
          extendBody: isGlass && !hideBottomNav,
          backgroundColor: isReels
              ? Colors.black
              : (Theme.of(context).brightness == Brightness.dark ? EnnvoColors.darkCanvas : EnnvoColors.lightCanvas),
          body: Stack(
            children: [
              IndexedStack(
                index: _tabIndex,
                children: [
                  if (_mountedTabs.contains(0))
                    ReelsScreen(
                      currentUser: _user,
                      isScreenVisible: _tabIndex == 0 && !_coveringRouteOpen && !_appInBackground,
                      hasFloatingGlassNav: isGlass && !hideBottomNav,
                      refreshNonce: _reelsRefreshNonce,
                      onOpenSearch: _openSearch,
                      onOpenProfile: _openUserProfile,
                      onOpenSettings: _openSettings,
                      onRequireAccount: _showDemoCreateAccountPrompt,
                      onCommentsSheetChanged: (open) {
                        if (mounted && _reelsCommentsOpen != open) {
                          setState(() => _reelsCommentsOpen = open);
                        }
                      },
                      onRegisterCloseComments: (cb) => _closeReelsComments = cb,
                    )
                  else
                    const SizedBox.shrink(),
                  if (_mountedTabs.contains(1))
                    FeedScreen(
                      currentUser: _user,
                      isScreenVisible: _tabIndex == 1 && !_coveringRouteOpen && !_appInBackground,
                      onOpenSearch: _openSearch,
                      onOpenProfile: _openUserProfile,
                      onOpenSettings: _openSettings,
                      onRequireAccount: _showDemoCreateAccountPrompt,
                    )
                  else
                    const SizedBox.shrink(),
                  if (_mountedTabs.contains(2))
                    MessagesScreen(
                      currentUser: _user,
                      onOpenProfile: _openUserProfile,
                    )
                  else
                    const SizedBox.shrink(),
                  if (_mountedTabs.contains(3))
                    ProfileScreen(
                      currentUser: _user,
                      onOpenSettings: _openSettings,
                      onUserUpdated: (updated) => setState(() => _user = updated),
                      onAccountSwitched: (switched) {
                        if (widget.onAccountSwitched != null) {
                          widget.onAccountSwitched!(switched);
                        } else {
                          setState(() => _user = switched);
                        }
                      },
                      onAddAccountRequested: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (routeCtx) => AuthScreen(
                              allowCancel: true,
                              onAuthenticated: (newUser) {
                                Navigator.of(routeCtx).pop();
                                if (widget.onAccountSwitched != null) {
                                  widget.onAccountSwitched!(newUser);
                                } else {
                                  setState(() => _user = newUser);
                                }
                              },
                            ),
                          ),
                        );
                      },
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 14,
                right: 14,
                child: ValueListenableBuilder<EnnvoInAppBanner?>(
                  valueListenable: InAppNotificationService.instance.activeBanner,
                  builder: (context, banner, _) {
                    final isDark = Theme.of(context).brightness == Brightness.dark;
                    final bannerBg = isDark
                        ? const Color(0xFF0E1525).withValues(alpha: 0.96)
                        : Colors.white.withValues(alpha: 0.98);
                    final badgeRingColor = isDark ? const Color(0xFF0E1525) : Colors.white;
                    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
                    final bodyColor = isDark
                        ? Colors.white.withValues(alpha: 0.82)
                        : const Color(0xFF475569);
                    final accentColor = banner == null
                        ? EnnvoColors.skyAccent
                        : (banner.kind == 'message'
                            ? EnnvoColors.skyAccent
                            : (banner.kind == 'song'
                                ? const Color(0xFFA855F7)
                                : const Color(0xFFF43F5E)));
                    return AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) {
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, -0.25),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: banner == null
                          ? const SizedBox.shrink()
                          : Dismissible(
                              key: ValueKey(banner.id),
                              direction: DismissDirection.up,
                              onDismissed: (_) => InAppNotificationService.instance.dismiss(),
                              child: GestureDetector(
                                onTap: () => _handleInAppBannerTap(banner),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: bannerBg,
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: isDark
                                          ? accentColor.withValues(alpha: 0.35)
                                          : accentColor.withValues(alpha: 0.24),
                                      width: 1.0,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          EnnvoAvatar(
                                            imageUrl: banner.avatarUrl,
                                            fallbackName: banner.title,
                                            radius: 19,
                                          ),
                                          Positioned(
                                            right: -2,
                                            bottom: -2,
                                            child: Container(
                                              width: 15,
                                              height: 15,
                                              decoration: BoxDecoration(
                                                color: accentColor,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: badgeRingColor,
                                                  width: 1.8,
                                                ),
                                              ),
                                              child: Icon(
                                                banner.kind == 'message'
                                                    ? Icons.chat_bubble_rounded
                                                    : (banner.kind == 'song'
                                                        ? Icons.music_note_rounded
                                                        : Icons.favorite_rounded),
                                                color: Colors.white,
                                                size: 8.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              banner.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: titleColor,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              banner.body,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: bodyColor,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (banner.previewUrl != null && banner.previewUrl!.trim().isNotEmpty)
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(10),
                                          child: SizedBox(
                                            width: 40,
                                            height: 44,
                                            child: EnnvoMediaImage(
                                              source: banner.previewUrl!.trim(),
                                              fit: BoxFit.cover,
                                              memCacheWidth: 140,
                                            ),
                                          ),
                                        )
                                      else
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                                          decoration: BoxDecoration(
                                            color: accentColor.withValues(alpha: isDark ? 0.18 : 0.12),
                                            borderRadius: BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            banner.kind == 'message'
                                                ? 'Reply'
                                                : (banner.kind == 'song' ? 'Listen' : 'View'),
                                            style: TextStyle(
                                              color: accentColor,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    );
                  },
                ),
              ),
              Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 14,
                right: 14,
                child: ValueListenableBuilder<CallSession?>(
                  valueListenable: InAppNotificationService.instance.activeIncomingCall,
                  builder: (context, incomingCall, _) {
                    if (incomingCall == null) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B1220),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: EnnvoColors.skyAccent.withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.38),
                            blurRadius: 22,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          EnnvoAvatar(
                            imageUrl: incomingCall.callerAvatar,
                            fallbackName: incomingCall.callerName,
                            radius: 22,
                            ringColor: EnnvoColors.success,
                            ringWidth: 2,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  incomingCall.callerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  incomingCall.isVideo
                                      ? 'Incoming video call...'
                                      : 'Incoming voice call...',
                                  style: const TextStyle(
                                    color: EnnvoColors.skyAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _declineIncomingCall(incomingCall),
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFFEF4444),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.call_end_rounded, size: 20),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            onPressed: () => _acceptIncomingCall(incomingCall),
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: Colors.white,
                            ),
                            icon: Icon(
                              incomingCall.isVideo
                                  ? Icons.videocam_rounded
                                  : Icons.call_rounded,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Positioned.fill(child: AdminNoticeOverlay()),
            ],
          ),
          bottomNavigationBar: hideBottomNav
              ? null
              : (isGlass
                  ? _FloatingGlassNavBar(
                      tabIndex: _tabIndex,
                      isDarkNav: isDarkNav,
                      user: _user,
                      unreadBadge: _unreadMessages,
                      onSelectTab: _selectTab,
                      onCreateTap: _openCreateModal,
                    )
                  : _ClassicBottomNavBar(
                      tabIndex: _tabIndex,
                      isReels: isReels,
                      isDarkNav: isDarkNav,
                      user: _user,
                      unreadBadge: _unreadMessages,
                      onSelectTab: _selectTab,
                      onCreateTap: _openCreateModal,
                    )),
        ),
      ),
    );
  }
}

class _ClassicBottomNavBar extends StatelessWidget {
  final int tabIndex;
  final bool isReels;
  final bool isDarkNav;
  final EnnvoUser user;
  final int unreadBadge;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCreateTap;

  const _ClassicBottomNavBar({
    required this.tabIndex,
    required this.isReels,
    required this.isDarkNav,
    required this.user,
    required this.unreadBadge,
    required this.onSelectTab,
    required this.onCreateTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isReels ? Colors.black : (isDarkNav ? EnnvoColors.darkNavBg : Colors.white);
    final borderTop = isReels ? Colors.transparent : (isDarkNav ? EnnvoColors.darkDivider : const Color(0xFFE5E7EB));

    Color iconColor(bool active) {
      if (isDarkNav) return active ? Colors.white : const Color(0xFF9CA3AF);
      return active ? EnnvoColors.royalBlue : const Color(0xFF9CA3AF);
    }

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: borderTop, width: 0.8)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelectTab(0),
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: EnnvoNavHomeIcon(
                      size: 24,
                      filled: tabIndex == 0,
                      color: iconColor(tabIndex == 0),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelectTab(1),
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: EnnvoNavFeedIcon(
                      size: 23.5,
                      filled: tabIndex == 1,
                      color: iconColor(tabIndex == 1),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: onCreateTap,
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 29,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10.5),
                        border: Border.all(
                          color: isDarkNav ? Colors.white.withValues(alpha: 0.9) : EnnvoColors.royalBlue,
                          width: 2.0,
                        ),
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        color: isDarkNav ? Colors.white : EnnvoColors.royalBlue,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelectTab(2),
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        EnnvoNavMessageIcon(
                          size: 25.5,
                          filled: tabIndex == 2,
                          color: iconColor(tabIndex == 2),
                        ),
                        if (unreadBadge > 0)
                          Positioned(
                            top: -2,
                            right: -5,
                            child: Container(
                              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: const BoxDecoration(
                                color: EnnvoColors.unreadRed,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                unreadBadge > 99 ? '99+' : unreadBadge.toString(),
                                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => onSelectTab(3),
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: EnnvoAvatar(
                      imageUrl: user.avatar,
                      fallbackName: user.name,
                      radius: 12.5,
                      ringColor: tabIndex == 3 ? EnnvoColors.primaryBlue : null,
                      ringWidth: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingGlassNavBar extends StatefulWidget {
  final int tabIndex;
  final bool isDarkNav;
  final EnnvoUser user;
  final int unreadBadge;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onCreateTap;

  const _FloatingGlassNavBar({
    required this.tabIndex,
    required this.isDarkNav,
    required this.user,
    required this.unreadBadge,
    required this.onSelectTab,
    required this.onCreateTap,
  });

  @override
  State<_FloatingGlassNavBar> createState() => _FloatingGlassNavBarState();
}

class _FloatingGlassNavBarState extends State<_FloatingGlassNavBar> {
  static const double _pillPad = 5.0;
  int? _dragHoverSlot;
  double? _dragFraction;
  bool _isDragging = false;

  double _resolvedPillWidth(BuildContext context) {
    final screenW = MediaQuery.of(context).size.width;
    return (screenW - 34.0).clamp(284.0, 356.0);
  }

  // Map 5 horizontal visual slots -> tab index (0, 1, null/create, 2, 3)
  int? _slotToTabIndex(int slot) => switch (slot) {
        0 => 0,
        1 => 1,
        3 => 2,
        4 => 3,
        _ => null,
      };

  int _tabIndexToSlot(int tab) => switch (tab) {
        0 => 0,
        1 => 1,
        2 => 3,
        3 => 4,
        _ => 0,
      };

  void _handleDragDx(double localDx, double pillWidth) {
    final innerW = pillWidth - (_pillPad * 2);
    final slotW = innerW / 5.0;
    final exactFraction = ((localDx - _pillPad - slotW * 0.5) / slotW).clamp(0.0, 4.0);
    final slot = ((localDx - _pillPad) / slotW).floor().clamp(0, 4);
    setState(() {
      _isDragging = true;
      _dragHoverSlot = slot;
      _dragFraction = exactFraction;
    });
    final mappedTab = _slotToTabIndex(slot);
    if (mappedTab != null && mappedTab != widget.tabIndex) {
      widget.onSelectTab(mappedTab);
    }
  }

  void _endDrag() {
    if (_isDragging || _dragHoverSlot != null || _dragFraction != null) {
      setState(() {
        _isDragging = false;
        _dragHoverSlot = null;
        _dragFraction = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pillWidth = _resolvedPillWidth(context);
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;
    final pillBg = widget.isDarkNav
        ? Colors.black.withValues(alpha: 0.56)
        : Colors.white.withValues(alpha: 0.86);
    final pillBorder = widget.isDarkNav
        ? Colors.white.withValues(alpha: 0.24)
        : const Color(0xFF0F172A).withValues(alpha: 0.08);
    final activePill = widget.isDarkNav
        ? Colors.white.withValues(alpha: _isDragging ? 0.28 : 0.20)
        : EnnvoColors.primaryBlue.withValues(alpha: _isDragging ? 0.20 : 0.14);

    Color iconColor(bool active) {
      if (widget.isDarkNav) return active ? Colors.white : Colors.white.withValues(alpha: 0.68);
      return active ? EnnvoColors.royalBlue : const Color(0xFF64748B);
    }

    final activeSlot = _dragHoverSlot ?? _tabIndexToSlot(widget.tabIndex);
    final slotWidth = (pillWidth - (_pillPad * 2)) / 5.0;
    final indicatorLeft = ((_dragFraction ?? activeSlot.toDouble()) * slotWidth)
        .clamp(0.0, slotWidth * 4.0);

    return ColoredBox(
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset + 8.0),
        child: Center(
          heightFactor: 1,
          child: GestureDetector(
            onHorizontalDragStart: (d) => _handleDragDx(d.localPosition.dx, pillWidth),
            onHorizontalDragUpdate: (d) => _handleDragDx(d.localPosition.dx, pillWidth),
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: _endDrag,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Container(
                  width: pillWidth,
                  height: 58,
                  padding: const EdgeInsets.all(_pillPad),
                  decoration: BoxDecoration(
                    color: pillBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: pillBorder, width: 1.0),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: widget.isDarkNav ? 0.28 : 0.06),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // Soft liquid-glass indicator orb with fluid continuous drag glide
                      AnimatedPositioned(
                        duration: Duration(milliseconds: _isDragging ? 45 : 260),
                        curve: Curves.easeOutQuint,
                        left: indicatorLeft,
                        top: 0,
                        bottom: 0,
                        width: slotWidth,
                        child: AnimatedScale(
                          scale: _isDragging ? 1.15 : 1.0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutQuint,
                          child: Container(
                            decoration: BoxDecoration(
                              color: activePill,
                              borderRadius: BorderRadius.circular(999),
                              border: _isDragging
                                  ? Border.all(
                                      color: widget.isDarkNav
                                          ? Colors.white.withValues(alpha: 0.34)
                                          : EnnvoColors.primaryBlue.withValues(alpha: 0.26),
                                      width: 1,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          _glassSlot(
                            onTap: () => widget.onSelectTab(0),
                            scaleUp: _isDragging && activeSlot == 0,
                            child: EnnvoNavHomeIcon(
                              size: 22,
                              filled: widget.tabIndex == 0,
                              color: iconColor(widget.tabIndex == 0),
                            ),
                          ),
                          _glassSlot(
                            onTap: () => widget.onSelectTab(1),
                            scaleUp: _isDragging && activeSlot == 1,
                            child: EnnvoNavFeedIcon(
                              size: 22,
                              filled: widget.tabIndex == 1,
                              color: iconColor(widget.tabIndex == 1),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: widget.onCreateTap,
                              behavior: HitTestBehavior.opaque,
                              child: Center(
                                child: AnimatedScale(
                                  scale: _isDragging && activeSlot == 2 ? 1.14 : 1.0,
                                  duration: const Duration(milliseconds: 120),
                                  child: Container(
                                    width: 35,
                                    height: 35,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [EnnvoColors.skyAccent, EnnvoColors.primaryBlue, EnnvoColors.deepRoyalBlue],
                                      ),
                                    ),
                                    child: const Icon(Icons.add_rounded, color: Colors.white, size: 19),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          _glassSlot(
                            onTap: () => widget.onSelectTab(2),
                            scaleUp: _isDragging && activeSlot == 3,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                EnnvoNavMessageIcon(
                                  size: 24,
                                  filled: widget.tabIndex == 2,
                                  color: iconColor(widget.tabIndex == 2),
                                ),
                                if (widget.unreadBadge > 0)
                                  Positioned(
                                    top: -2,
                                    right: -5,
                                    child: Container(
                                      constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                      decoration: const BoxDecoration(
                                        color: EnnvoColors.unreadRed,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        widget.unreadBadge > 99 ? '99+' : widget.unreadBadge.toString(),
                                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          _glassSlot(
                            onTap: () => widget.onSelectTab(3),
                            scaleUp: _isDragging && activeSlot == 4,
                            child: EnnvoAvatar(
                              imageUrl: widget.user.avatar,
                              fallbackName: widget.user.name,
                              radius: 12,
                              ringColor: widget.tabIndex == 3 ? EnnvoColors.primaryBlue : null,
                              ringWidth: 2,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _glassSlot({required VoidCallback onTap, required Widget child, bool scaleUp = false}) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: double.infinity,
          alignment: Alignment.center,
          child: AnimatedScale(
            scale: scaleUp ? 1.16 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            child: child,
          ),
        ),
      ),
    );
  }
}
