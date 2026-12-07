import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:piggywalletspinearn/PSHome/PSHome.dart';
import 'package:piggywalletspinearn/PSTool/PSNumberHelpers.dart';
import 'package:piggywalletspinearn/PSTool/PSTBAEventTool.dart';
import 'package:piggywalletspinearn/PSTool/ps_extension_help.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../PSBase/PSTbaBar.dart';
import '../PSDialog/PSDialog.dart';
import '../PSPigVC/PSPigCash.dart';
import '../PSPigVC/PSPigHome.dart';
import '../main.dart';
import 'PSNoticeHelp.dart';
import 'PSLocale.dart';

class PSLocalProvider extends ChangeNotifier {
  // 1. 私有构造函数（禁止外部直接创建实例）
  PSLocalProvider._();

  // 2. 静态单例实例
  static final PSLocalProvider _instance = PSLocalProvider._();

  // 3. 提供全局访问点
  static PSLocalProvider get instance => _instance;

  static const cashRewardBannerSeenKey = 'ps_cash_reward_banner_seen';
  static const _fortuneRewardKeyPrefix = 'ps_fortune_stage_reward.';
  static const _fortuneFirstDayKey = 'ps_fortune_first_local_day';

  Future<void>? _fortuneRewardWrites;
  double _fortuneCash = 0;
  double _fortuneProgress = 0;
  int _fortuneFirstDay = 0;

  bool isFortuneFirstDay([DateTime? now]) =>
      _fortuneFirstDay == _localDayKey(now ?? DateTime.now());

  static int _localDayKey(DateTime time) {
    final date = time.toLocal();
    return date.year * 10000 + date.month * 100 + date.day;
  }

  // SJTXModel txEntity = SJTXModel();

  String ps_account_id = '';
  String ps_tx_list = "";
  String ps_ratio_str = "90";

  bool ps_bg_music = true; // 存储的本地值
  bool ps_sound_music = true; // 存储的本地值
  bool ps_login_status = false; // 存储的本地值
  bool ps_scratch_status_0 = true;
  bool ps_scratch_status_1 = true;
  bool ps_scratch_status_2 = true;
  bool ps_scratch_status_3 = true;
  bool ps_scratch_status_4 = true;
  bool ps_scratch_status_5 = true;
  bool ps_scratch_status_6 = true;
  bool ps_scratch_status_7 = true;
  bool ps_scratch_status_8 = true;
  bool ps_scratch_guide = true;
  bool ps_old_guide = true;
  bool ps_new_guide = false;
  bool is_end_Scratch = true;
  bool ps_show_dolas_ani = false;
  bool ps_show_bubble = false;
  bool ps_show_box_guide = false;
  bool ps_cloak_status = false;
  bool ps_fk_number_status = false;
  bool ps_fk_decvice_status = false;
  bool ps_fk_ip_status = false;
  bool ps_fk_ad_short_show = false;
  bool ps_fk_ad_short_close = false;
  bool ps_dolas_800 = false;
  bool ps_dolas_1000 = false;
  bool ps_yunying_3 = false;
  bool ps_yunying_1 = false;
  bool ps_100_timer_star = false;
  bool ps_txing_status = false;
  bool ps_tx_first_status = false;
  bool ps_tx_last_status = false;
  bool ps_show_box_tips = false;
  bool ps_first_box_tips = false;
  bool ps_first_show_cash = false;
  bool ps_open_tx = false;
  bool ps_tx_task2_tips = false;
  bool ps_last_tx_end = false;
  bool ps_show_box = false;
  bool ps_tx_task3_tips = false;
  bool ps_tx_task4_tips = false;
  bool ps_tx_end_status = false;
  bool ps_afSwitch = true;
  bool ps_set_root = false;
  bool ps_af_status = false;
  bool ps_newA_guide = false;
  bool ps_good_review_status = false;
  bool ps_show_80_pop = false;
  bool ps_show_rank = false;
  bool ps_tx_ing_status = false;
  bool ps_install_status = false;

  int ps_scrach_unlock_index_0 = 0; // 存储的本地值
  int ps_scrach_unlock_index_1 = 0; // 存储的本地值
  int ps_ad_all_number = 0;
  double ps_dolas_number = 0.00;
  double ps_dolas_old_number = 0.0;
  double add_olduser_point = 0.03;
  int ps_ad_reawrd_all_number = 0;
  int ps_ad_short_show_number = 0;
  int ps_ad_short_close_number = 0;
  int ps_ad_show_index = 0;
  int ps_ad_show_number = 0;
  int ps_key_number = 0;
  int ps_account_seled_index = 0;
  int ps_tx_ing_account = 0;
  int ps_tx_ing_number = 0;
  int ps_tx_task_index = 0;
  int ps_current_ranking = 99;
  int ps_all_ranking = 388;
  int ps_rank_ad_count = 0;
  int ps_tx_card_index = 0;
  int ps_tx_wheel_index = 0;
  int ps_tx_bubble_index = 0;
  int ps_tx_quiz_index = 0;
  int ps_box_index = 0;
  int ps_card_number = 0;
  int ps_Level_number = 1; // 存储的本地值
  int ps_Level_inedx = 1; // 存储的本地值
  int ps_dice_number = 0;
  int ps_card_a_number = 0;
  int ps_scrach_end_number_0 = 0; // 存储的本地值
  int ps_scrach_end_number_1 = 0; // 存储的本地值
  int ps_scrach_end_number_2 = 0; // 存储的本地值
  int ps_scrach_end_number_3 = 0; // 存储的本地值
  int ps_scrach_end_number_4 = 0; // 存储的本地值
  int ps_scrach_end_number_5 = 0; // 存储的本地值
  int ps_scrach_end_number_6 = 0; // 存储的本地值
  int ps_currentNumberIndex = 0;
  int ps_domand_number = 0;
  int ps_tx_card_first = 0;
  int ps_tx_dice_index = 0;
  int ps_quiz_task_index = 0;
  int new_ad_console = 1;
  int ps_zhuan_number = 0;
  int ps_quiz_tap_index = 0;

  // int ps_login_index = 0;
  // int ps_tx_probability_index = 0;
  int ps_scratch_not_award_number = 0;

  // 主题类型
  int ps_quiz_model_index = 0;

  // 当前第几题
  int ps_quiz_num_index = 0;
  int ps_quzi_row = 0;
  int ps_wheel_number = 2;
  int ps_pig_level = 0;
  double ps_pig_level_index = 0.0;
  int ps_quiz_all_num = 0;
  int quiz_console = 5;

  String get ps_currentNumberIndexName => 'ps_currentNumberIndex';

  String get ps_dice_numberName => 'ps_dice_number';

  String get ps_domand_numberName => 'ps_domand_number';

  String get ps_sound_musicName => 'ps_sound_music';

  String get ps_bg_musicName => 'ps_bg_music';

  String get ps_Level_numberName => 'ps_Level_number';

  String get ps_Level_inedxName => 'ps_Level_inedx';

  String get ps_fk_number_statusName => 'ps_fk_number_status';

  String get ps_fk_ip_statusName => 'ps_fk_ip_status';

  String get ps_fk_decvice_statusName => 'ps_fk_decvice_status';

  String get ps_ad_show_numberName => 'ps_ad_show_number';

  String get ps_ad_all_numberName => 'ps_ad_all_number';

  String get ps_ad_show_indexName => 'ps_ad_show_index';

  String get ps_ad_reawrd_all_numberName => 'ps_ad_reawrd_all_number';

  String get ps_ad_short_show_numberName => 'ps_ad_short_show_number';

  String get ps_fk_ad_short_showName => 'ps_fk_ad_short_show';

  String get ps_ad_short_close_numberName => 'ps_ad_short_close_number';

  String get ps_fk_ad_short_closeName => 'ps_fk_ad_short_close';

  String get ps_new_guideName => 'ps_new_guide';

  String get ps_ratio_strName => 'ps_ratio_str';

  String get ps_dolas_1000Name => 'ps_dolas_1000';

  String get ps_dolas_800Name => 'ps_dolas_800';

  String get ps_100_timer_starName => 'ps_100_timer_star';

  String get ps_dolas_numberName => 'ps_dolas_number';

  String get ps_card_numberName => 'ps_card_number';

  String get ps_show_dolas_aniName => 'ps_show_dolas_ani';

  String get ps_box_indexName => 'ps_box_index';

  String get ps_txing_statusName => 'ps_txing_status';

  String get ps_tx_ing_numberName => 'ps_tx_ing_number';

  String get ps_account_seled_indexName => 'ps_account_seled_index';

  String get ps_tx_ing_accountName => 'ps_tx_ing_account';

  String get ps_tx_bubble_indexName => 'ps_tx_bubble_index';

  String get ps_tx_card_indexName => 'ps_tx_card_index';

  String get ps_tx_wheel_indexName => 'ps_tx_wheel_index';

  String get ps_tx_quiz_indexName => 'ps_tx_quiz_index';

  String get ps_tx_task_indexName => 'ps_tx_task_index';

  String get ps_tx_card_firstName => 'ps_tx_card_first';

  String get ps_account_idName => 'ps_account_id';

  String get ps_tx_dice_indexName => 'ps_tx_dice_index';

  // String get ps_login_indexName => 'ps_login_index';
  // String get ps_tx_probability_indexName => 'ps_tx_probability_index';
  String get ps_tx_first_statusName => 'ps_tx_first_status';

  String get ps_tx_last_statusName => 'ps_tx_last_status';

  String get ps_current_rankingName => 'ps_current_ranking';

  String get ps_all_rankingName => 'ps_all_ranking';

  String get ps_old_guideName => 'ps_old_guide';

  String get ps_scratch_not_award_numberName => 'ps_scratch_not_award_number';

  String get ps_cloak_statusName => 'ps_cloak_status';

  String get ps_show_box_tipsName => 'ps_show_box_tips';

  String get ps_first_box_tipsName => 'ps_first_box_tips';

  String get ps_first_show_cashName => 'ps_first_show_cash';

  String get ps_scratch_guideName => 'ps_scratch_guide';

  String get ps_open_txName => 'ps_open_tx';

  String get ps_tx_task2_tipsName => 'ps_tx_task2_tips';

  String get ps_last_tx_endName => 'ps_last_tx_end';

  String get is_end_ScratchName => 'is_end_Scratch';

  String get ps_yunying_1Name => 'ps_yunying_1';

  String get ps_yunying_3Name => 'ps_yunying_3';

  String get ps_show_boxName => 'ps_show_box';

  String get ps_tx_task3_tipsName => 'ps_tx_task3_tips';

  String get ps_tx_task4_tipsName => 'ps_tx_task4_tips';

  String get ps_tx_end_statusName => 'ps_tx_end_status';

  String get ps_dolas_old_numberName => 'ps_dolas_old_number';

  String get ps_afSwitchName => 'ps_afSwitch';

  String get ps_set_rootName => 'ps_set_root';

  String get ps_login_statusName => 'ps_login_status';

  String get ps_af_statusName => 'ps_af_status';

  String get ps_newA_guideName => 'ps_newA_guide';

  String get ps_good_review_statusName => 'ps_good_review_status';

  String get ps_card_a_numberName => 'ps_card_a_number';

  String get ps_quiz_model_indexName => 'ps_quiz_model_index';

  String get ps_quiz_num_indexName => 'ps_quiz_num_index';

  String get ps_quzi_rowName => 'ps_quzi_row';

  String get ps_wheel_numberName => 'ps_wheel_number';

  String get ps_pig_levelName => 'ps_pig_level';

  String get ps_pig_level_indexName => 'ps_pig_level_index';

  String get ps_quiz_task_indexName => 'ps_quiz_task_index';

  String get new_ad_consoleName => 'new_ad_console';

  String get ps_zhuan_numberName => 'ps_zhuan_number';

  String get ps_quiz_all_numName => 'ps_quiz_all_num';

  String get ps_quiz_tap_indexName => 'ps_quiz_tap_index';

  String get ps_show_80_popName => 'ps_show_80_pop';

  String get ps_show_rankName => 'ps_show_rank';

  String get ps_tx_ing_statusName => 'ps_tx_ing_status';

  String get add_olduser_pointName => 'add_olduser_point';

  String get ps_install_statusName => 'ps_install_status';

  String get quiz_consoleName => 'quiz_console';


  // 3. 初始化：从本地存储加载数据（组件初始化时调用）
  Future<void> syncPayoutCountry() async {
    final prefs = await SharedPreferences.getInstance();
    final country = PSLocale.current.country;
    final previous = prefs.getString('ps_payout_country');
    if (previous != null && previous != country) {
      // 不把上一国家的账号及渠道下标套用到另一国家。
      await prefs.setString(ps_account_idName, '');
      await prefs.setInt(ps_account_seled_indexName, 0);
      await prefs.setInt(ps_tx_ing_accountName, 0);
      for (final key in ['ps_payout_method', 'ps_payout_name', 'ps_payout_cpf', 'ps_payout_type']) {
        await prefs.remove(key);
      }
    }
    await prefs.setString('ps_payout_country', country);
    await init();
  }

  Future<void> init() async {
    final openedAt = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    // 从本地读取值（key自定义，需与存储时一致）
    // ps_tx_probability_index = prefs.getInt('ps_tx_probability_index') ?? 0;
    // ps_login_index = prefs.getInt('ps_login_index') ?? 0;
    ps_tx_dice_index = prefs.getInt('ps_tx_dice_index') ?? 0;
    ps_tx_card_first = prefs.getInt('ps_tx_card_first') ?? 0;
    ps_domand_number = prefs.getInt('ps_domand_number') ?? 0;
    ps_dice_number = prefs.getInt('ps_dice_number') ?? 0;
    ps_card_number = prefs.getInt('ps_card_number') ?? 0;
    ps_box_index = prefs.getInt('ps_box_index') ?? 0;
    ps_tx_quiz_index = prefs.getInt('ps_tx_quiz_index') ?? 0;
    ps_wheel_number = prefs.getInt('ps_wheel_number') ?? 0;
    ps_pig_level = prefs.getInt('ps_pig_level') ?? 0;
    final fortuneRewards = _readFortuneRewards(prefs);
    _fortuneCash = fortuneRewards.cash;
    _fortuneProgress = fortuneRewards.progress;
    ps_pig_level_index =
        (prefs.getDouble('ps_pig_level_index') ?? 0.0) +
        _fortuneProgress;
    add_olduser_point = prefs.getDouble('add_olduser_point') ?? 0.03;
    ps_tx_card_index = prefs.getInt('ps_tx_card_index') ?? 0;
    ps_tx_wheel_index = prefs.getInt('ps_tx_wheel_index') ?? 0;
    ps_tx_bubble_index = prefs.getInt('ps_tx_bubble_index') ?? 0;
    ps_current_ranking = prefs.getInt('ps_current_ranking') ?? 99;
    ps_all_ranking = prefs.getInt('ps_all_ranking') ?? 388;
    ps_rank_ad_count = prefs.getInt('ps_rank_ad_count') ?? 388;
    ps_tx_task_index = prefs.getInt('ps_tx_task_index') ?? 0;
    ps_quiz_task_index = prefs.getInt('ps_quiz_task_index') ?? 0;
    ps_tx_ing_account = PSLocale.paymentIndex(prefs.getInt('ps_tx_ing_account') ?? 0);
    ps_tx_ing_number = prefs.getInt('ps_tx_ing_number') ?? 0;
    ps_card_a_number = prefs.getInt('ps_card_a_number') ?? 0;
    ps_quiz_model_index = prefs.getInt('ps_quiz_model_index') ?? 0;
    ps_quiz_num_index = prefs.getInt('ps_quiz_num_index') ?? 0;
    ps_zhuan_number = prefs.getInt('ps_zhuan_number') ?? 0;
    ps_quiz_all_num = prefs.getInt('ps_quiz_all_num') ?? 0;
    ps_quiz_tap_index = prefs.getInt('ps_quiz_tap_index') ?? 0;
    ps_scratch_not_award_number =
        prefs.getInt('ps_scratch_not_award_number') ?? 0;
    ps_account_seled_index = PSLocale.paymentIndex(prefs.getInt('ps_account_seled_index') ?? 0);
    ps_scrach_unlock_index_0 = prefs.getInt('ps_scrach_unlock_index_0') ?? 0;
    ps_scrach_unlock_index_1 = prefs.getInt('ps_scrach_unlock_index_1') ?? 0;
    ps_ad_short_show_number = prefs.getInt('ps_ad_short_show_number') ?? 0;
    ps_ad_short_close_number = prefs.getInt('ps_ad_short_close_number') ?? 0;
    ps_ad_show_number = prefs.getInt('ps_ad_show_number') ?? 0;
    ps_key_number = prefs.getInt('ps_key_number') ?? 0;
    ps_quzi_row = prefs.getInt('ps_quzi_row') ?? 0;
    ps_wheel_number = prefs.getInt('ps_wheel_number') ?? 3;
    quiz_console = prefs.getInt('quiz_console') ?? 5;
    new_ad_console = prefs.getInt('new_ad_console') ?? 1;
    ps_bg_music = prefs.getBool('ps_bg_music') ?? true;
    ps_sound_music = prefs.getBool('ps_sound_music') ?? true;
    ps_tx_task3_tips = prefs.getBool('ps_tx_task3_tips') ?? false;
    ps_tx_task4_tips = prefs.getBool('ps_tx_task4_tips') ?? false;
    ps_txing_status = prefs.getBool('ps_txing_status') ?? false;
    ps_login_status = prefs.getBool('ps_login_status') ?? false;
    ps_good_review_status = prefs.getBool('ps_good_review_status') ?? false;
    ps_open_tx = prefs.getBool('ps_open_tx') ?? false;
    ps_install_status = prefs.getBool('ps_install_status') ?? false;
    final savedFortuneFirstDay = prefs.getInt(_fortuneFirstDayKey);
    // 旧安装只保存了最近一次打开日期，不能把升级当天当作首日。
    _fortuneFirstDay =
        savedFortuneFirstDay ??
        (ps_install_status || prefs.containsKey('ps_day_date')
            ? 0
            : _localDayKey(openedAt));
    if (savedFortuneFirstDay == null) {
      await prefs.setInt(_fortuneFirstDayKey, _fortuneFirstDay);
    }
    ps_show_box = prefs.getBool('ps_show_box') ?? false;
    ps_afSwitch = prefs.getBool('ps_afSwitch') ?? true;
    ps_set_root = prefs.getBool('ps_set_root') ?? false;
    ps_show_rank = prefs.getBool('ps_show_rank') ?? false;
    ps_af_status = prefs.getBool('ps_af_status') ?? false;
    is_end_Scratch = prefs.getBool('is_end_Scratch') ?? true;
    ps_cloak_status = prefs.getBool('ps_cloak_status') ?? false;
    ps_show_box_tips = prefs.getBool('ps_show_box_tips') ?? false;
    ps_first_box_tips = prefs.getBool('ps_first_box_tips') ?? false;
    ps_fk_number_status = prefs.getBool('ps_fk_number_status') ?? false;
    ps_fk_decvice_status = prefs.getBool('ps_fk_decvice_status') ?? false;
    ps_fk_ad_short_show = prefs.getBool('ps_fk_ad_short_show') ?? false;
    ps_fk_ad_short_close = prefs.getBool('ps_fk_ad_short_close') ?? false;
    ps_fk_ip_status = prefs.getBool('ps_fk_ip_status') ?? false;
    ps_newA_guide = prefs.getBool('ps_newA_guide') ?? false;
    ps_scratch_guide = prefs.getBool('ps_scratch_guide') ?? true;
    ps_old_guide = prefs.getBool('ps_old_guide') ?? true;
    ps_new_guide = prefs.getBool('ps_new_guide') ?? false;
    ps_show_bubble = prefs.getBool('ps_show_bubble') ?? false;
    ps_show_dolas_ani = prefs.getBool('ps_show_dolas_ani') ?? false;
    ps_show_box_guide = prefs.getBool('ps_show_box_guide') ?? false;
    ps_dolas_800 = prefs.getBool('ps_dolas_800') ?? false;
    ps_dolas_1000 = prefs.getBool('ps_dolas_1000') ?? false;
    ps_100_timer_star = prefs.getBool('ps_100_timer_star') ?? false;
    ps_tx_first_status = prefs.getBool('ps_tx_first_status') ?? false;
    ps_tx_last_status = prefs.getBool('ps_tx_last_status') ?? false;
    ps_first_show_cash = prefs.getBool('ps_first_show_cash') ?? false;
    ps_tx_task2_tips = prefs.getBool('ps_tx_task2_tips') ?? false;
    ps_last_tx_end = prefs.getBool('ps_last_tx_end') ?? false;
    ps_yunying_3 = prefs.getBool('ps_yunying_3') ?? false;
    ps_yunying_1 = prefs.getBool('ps_yunying_1') ?? false;
    ps_tx_end_status = prefs.getBool('ps_tx_end_status') ?? false;
    ps_show_80_pop = prefs.getBool('ps_show_80_pop') ?? false;
    ps_tx_ing_status = prefs.getBool('ps_tx_ing_status') ?? false;
    ps_ad_reawrd_all_number = prefs.getInt('ps_ad_reawrd_all_number') ?? 0;
    ps_ad_all_number = prefs.getInt('ps_ad_all_number') ?? 0;
    ps_dolas_number = (prefs.getDouble('ps_dolas_number') ?? 0.0) + _fortuneCash;
    ps_dolas_old_number =
        (prefs.getDouble('ps_dolas_old_number') ?? 0.0) + _fortuneCash;
    ps_ad_show_index = prefs.getInt('ps_ad_show_index') ?? 0;
    ps_Level_number = prefs.getInt('ps_Level_number') ?? 1;
    ps_Level_inedx = prefs.getInt('ps_Level_inedx') ?? 1;
    ps_scrach_end_number_0 = prefs.getInt('ps_scrach_end_number_0') ?? 0;
    ps_scrach_end_number_1 = prefs.getInt('ps_scrach_end_number_1') ?? 0;
    ps_scrach_end_number_2 = prefs.getInt('ps_scrach_end_number_2') ?? 0;
    ps_scrach_end_number_3 = prefs.getInt('ps_scrach_end_number_3') ?? 0;
    ps_scrach_end_number_4 = prefs.getInt('ps_scrach_end_number_4') ?? 0;
    ps_scrach_end_number_5 = prefs.getInt('ps_scrach_end_number_5') ?? 0;
    ps_scrach_end_number_6 = prefs.getInt('ps_scrach_end_number_6') ?? 0;
    ps_currentNumberIndex = prefs.getInt('ps_currentNumberIndex') ?? 0;
    ps_scratch_status_0 = prefs.getBool('ps_scratch_status_0') ?? true;
    ps_scratch_status_1 = prefs.getBool('ps_scratch_status_1') ?? true;
    ps_scratch_status_2 = prefs.getBool('ps_scratch_status_2') ?? true;
    ps_scratch_status_3 = prefs.getBool('ps_scratch_status_3') ?? true;
    ps_scratch_status_4 = prefs.getBool('ps_scratch_status_4') ?? true;
    ps_scratch_status_5 = prefs.getBool('ps_scratch_status_5') ?? true;
    ps_scratch_status_6 = prefs.getBool('ps_scratch_status_6') ?? true;
    ps_scratch_status_7 = prefs.getBool('ps_scratch_status_7') ?? true;
    ps_scratch_status_8 = prefs.getBool('ps_scratch_status_8') ?? true;
    ps_ratio_str = prefs.getString('ps_ratio_str') ?? '90';
    ps_account_id = prefs.getString('ps_account_id') ?? '';
    ps_tx_list = prefs.getString("ps_tx_list") ?? "";
    // init tx
    // if (ps_tx_list.isEmpty) {
    //   String jsonTXString = await rootBundle.loadString("ps_tx_list".jsons());
    //   Map<String, dynamic> json_tx = jsonDecode(jsonTXString);
    //   prefs.setString('ps_tx_list',jsonTXString);
    //   txEntity = SJTXModel.fromJson(json_tx);
    // } else {
    //   String jsonTXString = prefs.getString('ps_tx_list') ?? "";
    //   Map<String, dynamic> json_tx = jsonDecode(jsonTXString);
    //   txEntity = SJTXModel.fromJson(json_tx);
    // }
    notifyListeners(); // 加载完成后通知UI更新
  }

  /// 记录美元奖励弹窗已出现。转盘和答题从第二次起允许展示横幅。
  Future<bool> recordCashRewardDialogShown() async {
    final prefs = await SharedPreferences.getInstance();
    final previouslyShown = prefs.getBool(cashRewardBannerSeenKey) ?? false;
    if (!previouslyShown) {
      await prefs.setBool(cashRewardBannerSeenKey, true);
    }
    return previouslyShown;
  }

  // 美元累计计入余额，钻石和金币只计入各自阶段的进度。
  ({double cash, double progress}) _readFortuneRewards(SharedPreferences prefs) {
    var cash = 0.0;
    var progress = 0.0;
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_fortuneRewardKeyPrefix)) continue;
      final encoded = prefs.get(key);
      if (encoded is! String) continue;
      try {
        if (jsonDecode(encoded) case [int stage, num amount]
            when amount.isFinite && amount > 0) {
          if (stage == 0) {
            cash += amount;
          } else if (stage == ps_pig_level) {
            progress += amount;
          }
        }
      } on FormatException {
        continue;
      }
    }
    return (cash: cash, progress: progress);
  }

  static String _fortuneRewardKey(String taskId) =>
      '$_fortuneRewardKeyPrefix${base64Url.encode(utf8.encode(taskId))}';

  Future<bool> hasCreditedFortuneReward(String taskId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.containsKey(_fortuneRewardKey(taskId));
    } catch (_) {
      return false;
    }
  }

  /// 串行写入奖励，以奖励 ID 为键同时保存阶段和余额增量。
  Future<bool> creditFortuneReward({
    required String taskId,
    required int stage,
    required double amount,
    bool allowPreviousStage = false,
  }) async {
    if (taskId.trim().isEmpty ||
        stage < 0 ||
        stage > 2 ||
        !amount.isFinite ||
        amount <= 0) {
      return false;
    }
    final previous = _fortuneRewardWrites;
    final pending = Completer<void>();
    _fortuneRewardWrites = pending.future;
    var saved = false;
    try {
      if (previous != null) await previous;
      final prefs = await SharedPreferences.getInstance();
      final key = _fortuneRewardKey(taskId);
      final currentStage = prefs.getInt(ps_pig_levelName) ?? 0;
      if (prefs.containsKey(key) ||
          (currentStage != stage &&
              (!allowPreviousStage || stage > currentStage))) {
        return false;
      }

      final isCash = stage == 0;
      final firstCash = isCash && ps_dolas_number <= 0;
      try {
        saved = await prefs.setString(key, jsonEncode([stage, amount]));
      } finally {
        if (!saved) {
          await prefs.reload();
          await init();
        }
      }
      if (!saved) return false;

      if (firstCash) await updateBool(ps_first_show_cashName, true);
      await init();
      if (!isCash && ps_pig_level != stage) return true;
      if (isCash) {
        PSPigDolasUpdateNotificationService.sendToQuizProgressNotification(0);
      }
      await _finishBalanceUpdate(
        isCash ? ps_dolas_numberName : ps_pig_level_indexName,
        isCash ? ps_dolas_number : ps_pig_level_index,
        saved,
      );
    } catch (error) {
      'Could not update Fortune reward balance: ${error.runtimeType}'.log();
    } finally {
      pending.complete();
      if (identical(_fortuneRewardWrites, pending.future)) {
        _fortuneRewardWrites = null;
      }
    }
    return saved;
  }

  // 通用bool
  Future<bool> updateBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    final result = await prefs.setBool(key, value);
    await init();
    return result;
  }

  // 通用int
  Future<bool> updateint(String key, int value) async {
    final prefs = await SharedPreferences.getInstance();
    final result = await prefs.setInt(key, value);
    await init();
    return result;
  }

  // 通用double
  Future<bool> updatedouble(String key, double value) async {
    // Progress callers include every reward already visible in the provider.
    final fortuneProgressAtCall = _fortuneProgress;
    final prefs = await SharedPreferences.getInstance();
    final isCash = key == ps_dolas_numberName;
    final isProgress = key == ps_pig_level_indexName;
    if (isCash && ps_dolas_number <= 0) {
      await updateBool(ps_first_show_cashName, true);
    }
    if (isCash && value > 0) {
      PSPigDolasUpdateNotificationService.sendToQuizProgressNotification(0);
      await updatedouble(
        ps_dolas_old_numberName,
        (prefs.getDouble(ps_dolas_old_numberName) ?? 0.0) + value,
      );
    }
    if (isCash) {
      value += prefs.getDouble(ps_dolas_numberName) ?? 0.0;
    } else if (isProgress) {
      value -= fortuneProgressAtCall;
    }
    final result = await prefs.setDouble(key, value);
    final fortuneCredit = isCash
        ? _fortuneCash
        : isProgress
        ? _fortuneProgress
        : 0;
    final effectiveValue = value + fortuneCredit;
    await _finishBalanceUpdate(key, effectiveValue, result);
    return result;
  }

  Future<void> _finishBalanceUpdate(String key, double value, bool result) async {
    if (key == PSLocalProvider.instance.ps_pig_level_indexName) {
      PSPigCashNotificationService.sendToQuizProgressNotification(0);
      PSPigDolasUpdateNotificationService.sendToQuizProgressNotification(0);
    }
    // 开始提现
    'value=${value},ps_pig_level=$ps_pig_level, ps_show_rank=$ps_show_rank'.log();
    if (key == PSLocalProvider.instance.ps_pig_level_indexName && value >= 10 && ps_pig_level == 2 && ps_show_rank == false){
      await updateBool(ps_tx_ing_statusName, true);
      await updateint(ps_tx_task_indexName, 0);
      await updateint(ps_tx_quiz_indexName, 0);
      await updateint(ps_tx_quiz_indexName, 0);
      await updateint(ps_tx_bubble_indexName, 0);
      if (homeKey.currentState?.mounted ?? false){
        // 到达100升级钻石猪
        homeKey.currentState!.context.tipShow(PSTXRankDialog());
      }
      await updateBool(ps_show_rankName, true);
      PSPigCashNotificationService.sendToQuizProgressNotification(0);
    }
    Future.delayed(Duration(seconds: 1),() async {
      // 升级逻辑 + 1
      if (key == PSLocalProvider.instance.ps_dolas_numberName && value >= PSNumberHelpers().intModel!.eqRange.first && ps_pig_level == 0){
        await updateint(ps_pig_levelName, ps_pig_level + 1);
        await updatedouble(ps_pig_level_indexName, _fortuneProgress);
        PSPigCashNotificationService.sendToQuizProgressNotification(0);
        if (homeKey.currentState?.mounted ?? false){
          // 到达100升级钻石猪
          homeKey.currentState!.context.tipShow(PSdolls100Dialog());
        }
      }
      // +2
      if (key == PSLocalProvider.instance.ps_pig_level_indexName && value >= 20 && ps_pig_level == 1){
        await updateint(ps_pig_levelName, ps_pig_level + 1);
        await updatedouble(ps_pig_level_indexName, _fortuneProgress);
        PSPigCashNotificationService.sendToQuizProgressNotification(0);
        if (homeKey.currentState?.mounted ?? false){
          // 到达2升级金猪
          homeKey.currentState!.context.tipShow(PSGuide4Dialog());
        }
      }
    });

    if (key == PSLocalProvider.instance.ps_dolas_numberName && value > 0){
      trigger.check(PSLocalProvider.instance.ps_dolas_number.toInt(), onTrigger: (level) {
        print("触发 → 达到 $level");
        ps_event_fire('cash_money_detail', {'money_from' : level});
      });
      await updateBool(ps_show_dolas_aniName, true);
    }
    await init();
    if (result && key == ps_dolas_numberName) {
      PSNoticeHelp().startSJForegroundService();
    }
  }

  // 通用String
  Future<bool> updateString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    final result = await prefs.setString(key, value);
    await init();
    return result;
  }

  // Future<void> updateTXInStatus(int status) async {
  //   SharedPreferences sharedPreferences = await SharedPreferences.getInstance();
  //   txEntity.tx_info[ps_tx_ing_account].tx_list[ps_tx_ing_number].status = status;
  //   sharedPreferences.setString('ps_tx_list', jsonEncode(txEntity.toJson()));
  //   String jsonTXString = sharedPreferences.getString('ps_tx_list') ?? "";
  //   Map<String, dynamic> json_tx = jsonDecode(jsonTXString);
  //   txEntity = SJTXModel.fromJson(json_tx);
  // }
}
