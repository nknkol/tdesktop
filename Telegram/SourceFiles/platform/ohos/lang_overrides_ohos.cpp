/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/lang_overrides_ohos.h"

#include "lang/lang_keys.h"

namespace Platform {
namespace {

struct Translation {
	ushort key;
	const char *text;
};

const Translation kChinese[] = {
	{ tr::lng_settings_harmony_disable_restrictions.base,
		"关闭禁止转发或者复制" },
	{ tr::lng_settings_harmony_disable_restrictions_about.base,
		"允许转发、复制和保存受保护的聊天内容。"
		"服务器仍会拒绝转发受限制的消息。" },
	{ tr::lng_settings_harmony_permissions.base, "系统权限" },
	{ tr::lng_settings_harmony_permission_camera.base, "相机" },
	{ tr::lng_settings_harmony_permission_microphone.base, "麦克风" },
	{ tr::lng_settings_harmony_permission_pasteboard.base, "读取剪贴板" },
	{ tr::lng_settings_harmony_permission_downloads.base, "下载文件夹" },
	{ tr::lng_settings_harmony_permission_other.base, "其他权限" },
	{ tr::lng_settings_harmony_permission_unknown.base, "检查中…" },
	{ tr::lng_settings_harmony_permission_granted.base, "已允许" },
	{ tr::lng_settings_harmony_permission_denied.base, "未允许" },
	{ tr::lng_settings_harmony_permissions_about.base,
		"点击未允许的权限可以跳转到系统授权界面；"
		"拒绝下载文件夹权限时，下载的文件会先存到应用缓存，"
		"完成后再提示保存到指定位置。" },
};

} // namespace

void ApplyLangOverrides(const QString &langId, std::vector<QString> &values) {
	if (!langId.startsWith(u"zh"_q)) {
		return;
	}
	for (const auto &translation : kChinese) {
		if (translation.key < values.size()) {
			values[translation.key] = QString::fromUtf8(translation.text);
		}
	}
}

} // namespace Platform
