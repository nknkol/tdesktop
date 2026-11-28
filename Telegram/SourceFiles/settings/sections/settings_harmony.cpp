/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "settings/sections/settings_harmony.h"

#ifdef Q_OS_OHOS
#include "platform/ohos/file_save_ohos.h"
#include "platform/ohos/permissions_ohos.h"
#include "platform/ohos/specific_ohos.h"
#include "webview/webview_embed.h"
#include "webview/webview_interface.h"

#include <QtCore/QFile>
#include <QtWidgets/QVBoxLayout>
#include <QtWidgets/QWidget>
#endif // Q_OS_OHOS

#include "settings/settings_common_session.h"
#include "window/main_window.h"
#include "window/window_session_controller.h"

#include "core/application.h"
#include "core/core_settings.h"
#include "core/sharing_restrictions.h"
#include "lang/lang_keys.h"
#include "settings/settings_builder.h"
#include "settings/sections/settings_main.h"
#include "ui/vertical_list.h"
#include "ui/widgets/buttons.h"
#include "ui/wrap/vertical_layout.h"
#include "styles/style_menu_icons.h"
#include "styles/style_settings.h"

#include <rpl/rpl.h>

#include <memory>
#include <vector>

namespace Settings {
namespace {

using namespace Builder;

#ifdef Q_OS_OHOS
[[nodiscard]] std::vector<QString> PermissionIds() {
	return {
		u"ohos.permission.CAMERA"_q,
		u"ohos.permission.MICROPHONE"_q,
		u"ohos.permission.READ_PASTEBOARD"_q,
		u"ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY"_q,
	};
}

[[nodiscard]] rpl::producer<QString> PermissionTitle(int index) {
	switch (index) {
	case 0: return tr::lng_settings_harmony_permission_camera();
	case 1: return tr::lng_settings_harmony_permission_microphone();
	case 2: return tr::lng_settings_harmony_permission_pasteboard();
	case 3: return tr::lng_settings_harmony_permission_downloads();
	}
	return tr::lng_settings_harmony_permission_other();
}

[[nodiscard]] QStringList PermissionKeywords(int index) {
	switch (index) {
	case 0: return { u"permission"_q, u"camera"_q, u"harmony"_q };
	case 1: return { u"permission"_q, u"microphone"_q, u"harmony"_q };
	case 2: return { u"permission"_q, u"clipboard"_q, u"harmony"_q };
	case 3: return { u"permission"_q, u"downloads"_q, u"harmony"_q };
	}
	return { u"permission"_q };
}

#ifdef Q_OS_OHOS
void LogWebviewDiag(const QString &line) {
	auto log = QFile(::psAppCachePath() + u"webview-diag.log"_q);
	if (log.open(QIODevice::WriteOnly | QIODevice::Append)) {
		log.write(line.toUtf8());
	}
}

void OpenWebviewTest(QWidget *parent) {
	auto host = new QWidget(parent);
	host->setAttribute(Qt::WA_DeleteOnClose);
	host->setWindowTitle(u"ArkWeb test"_q);
	host->resize(900, 620);
	auto layout = new QVBoxLayout(host);
	layout->setContentsMargins(0, 0, 0, 0);
	auto config = Webview::WindowConfig();
	config.mode = Webview::WindowMode::Embedded;
	auto webview = new Webview::Window(host, config);
	if (const auto widget = webview->widget()) {
		layout->addWidget(widget);
	}
	webview->setMessageHandler([=] (Webview::Message message) {
		LogWebviewDiag(u"message source="_q
			+ QString::fromStdString(message.sourceUrl)
			+ u" text="_q
			+ QString::fromStdString(message.text)
			+ QChar('\n'));
	});
	webview->init(R"(
window.__arkwebProbe = 'ok';
setTimeout(function () {
	if (window.external && window.external.invoke) {
		window.external.invoke(JSON.stringify(['probe', window.__arkwebProbe]));
	}
}, 800);
)");
	webview->navigate(u"https://www.baidu.com"_q);
	QObject::connect(host, &QObject::destroyed, [=] {
		delete webview;
	});
	host->show();
}
#endif // Q_OS_OHOS

void BuildPermissionsBlock(SectionBuilder &builder) {
	const auto ids = std::make_shared<std::vector<QString>>(PermissionIds());
	using Statuses = std::vector<rpl::variable<QString>>;
	const auto statuses = std::make_shared<Statuses>();
	statuses->reserve(ids->size());

	const auto apply = [=](Platform::Permissions::States states) {
		for (const auto &state : states) {
			for (auto i = 0, count = int(ids->size()); i != count; ++i) {
				if ((*ids)[i] != state.id) {
					continue;
				}
				(*statuses)[i].force_assign(state.granted
					? tr::lng_settings_harmony_permission_granted(tr::now)
					: tr::lng_settings_harmony_permission_denied(tr::now));
			}
		}
	};

	builder.addSubsectionTitle({
		.id = u"harmony/permissions"_q,
		.title = tr::lng_settings_harmony_permissions(),
		.keywords = { u"permission"_q, u"harmony"_q },
	});

	for (auto i = 0, count = int(ids->size()); i != count; ++i) {
		statuses->emplace_back(
			tr::lng_settings_harmony_permission_unknown(tr::now));

		const auto index = i;
		const auto id = (*ids)[i];
		builder.addButton({
			.id = u"harmony/permission/"_q + id,
			.title = PermissionTitle(index),
			.st = &st::settingsButtonNoIcon,
			.label = (*statuses)[index].value(),
			.onClick = [=] {
				Platform::Permissions::Request(
					id,
					[=](Platform::Permissions::States states) {
						apply(std::move(states));
						Platform::File::RefreshDownloadDirectory();
					});
			},
			.keywords = PermissionKeywords(index),
		});
	}

	Platform::Permissions::Query(apply);

	builder.addSkip();
	builder.addDividerText(
		tr::lng_settings_harmony_permissions_about());

	builder.addButton({
		.id = u"harmony/webview_test"_q,
		.title = rpl::single(u"测试内嵌网页（ArkWeb）"_q),
		.st = &st::settingsButtonNoIcon,
		.onClick = [] {
			OpenWebviewTest(nullptr);
		},
		.keywords = { u"webview"_q, u"arkweb"_q, u"test"_q },
	});
}
#endif // Q_OS_OHOS

void BuildHarmonySection(SectionBuilder &builder) {
	const auto disabled = Core::SharingRestrictionsDisabled();

	const auto toggle = builder.addButton({
		.id = u"harmony/restrictions_disable"_q,
		.title = tr::lng_settings_harmony_disable_restrictions(),
		.st = &st::settingsButtonNoIcon,
		.toggled = rpl::single(disabled),
		.keywords = { u"harmony"_q, u"forward"_q, u"copy"_q, u"save"_q },
	});

	if (toggle) {
		toggle->toggledValue(
		) | rpl::filter([=](bool value) {
			return (value != Core::SharingRestrictionsDisabled());
		}) | rpl::on_next([=](bool value) {
			Core::App().settings().writePref<bool>(
				Core::kSharingRestrictionsDisabledKey,
				value);
			Core::App().saveSettingsDelayed();
			Core::SetSharingRestrictionsDisabled(value);
		}, toggle->lifetime());
	}

	builder.addSkip();
	builder.addDividerText(
		tr::lng_settings_harmony_disable_restrictions_about());

#ifdef Q_OS_OHOS
	BuildPermissionsBlock(builder);
#endif // Q_OS_OHOS
}

class Harmony : public Section<Harmony> {
public:
	Harmony(
		QWidget *parent,
		not_null<Window::SessionController*> controller);

	[[nodiscard]] rpl::producer<QString> title() override;

private:
	void setupContent();

};

const auto kMeta = BuildHelper({
	.id = Harmony::Id(),
	.parentId = MainId(),
	.title = &tr::lng_settings_harmony,
	.icon = &st::menuIconSharing,
}, [](SectionBuilder &builder) {
	BuildHarmonySection(builder);
});

const SectionBuildMethod kHarmonySection = kMeta.build;

Harmony::Harmony(
	QWidget *parent,
	not_null<Window::SessionController*> controller)
: Section(parent, controller) {
	setupContent();
}

rpl::producer<QString> Harmony::title() {
	return tr::lng_settings_harmony();
}

void Harmony::setupContent() {
	const auto content = Ui::CreateChild<Ui::VerticalLayout>(this);

	build(content, kHarmonySection);

	Ui::ResizeFitChild(this, content);
}

} // namespace

Type HarmonyId() {
	return Harmony::Id();
}

} // namespace Settings
