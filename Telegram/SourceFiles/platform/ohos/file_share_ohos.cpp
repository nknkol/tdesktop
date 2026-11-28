/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/file_share_ohos.h"

#include "api/api_common.h"
#include "apiwrap.h"
#include "base/debug_log.h"
#include "boxes/share_box.h"
#include "core/application.h"
#include "data/data_chat_participant_status.h"
#include "data/data_session.h"
#include "dialogs/dialogs_key.h"
#include "main/main_session.h"
#include "mainwidget.h"
#include "platform/ohos/specific_ohos.h"
#include "storage/localimageloader.h"
#include "storage/storage_media_prepare.h"
#include "styles/style_boxes.h"
#include "ui/chat/attach/attach_prepare.h"
#include "ui/layers/layer_manager.h"
#include "window/window_controller.h"
#include "window/window_session_controller.h"

#include <QtCore/QFile>
#include <QtCore/QJsonArray>
#include <QtCore/QJsonObject>
#include <QtCore/QMimeData>
#include <QtCore/QUrl>

#include <base/algorithm.h>
#include <rpl/rpl.h>

#include <crl/crl_on_main.h>

namespace Platform {
namespace {

void LogDiag(const QString &line) {
	auto log = QFile(::psAppCachePath() + u"drag-diag.log"_q);
	if (log.open(QIODevice::WriteOnly | QIODevice::Append)) {
		log.write(("share: " + line + "\n").toUtf8());
	}
}

QStringList PendingShare;
rpl::lifetime PendingShareLifetime;

void SendSharedFiles(
		not_null<Window::SessionController*> controller,
		not_null<Data::Thread*> thread,
		const QStringList &paths) {
	LogDiag(u"sending "_q + QString::number(paths.size())
		+ u" file(s)"_q);
	controller->content()->sendPaths(thread, paths);
}

void SendSharedFilesDirectly(
		not_null<Window::SessionController*> controller,
		const std::vector<not_null<Data::Thread*>> &threads,
		const QStringList &paths,
		Api::SendOptions options) {
	const auto premium = controller->session().premium();
	auto sent = 0;
	for (const auto &thread : threads) {
		auto list = Storage::PrepareMediaList(
			paths,
			st::sendMediaPreviewSize,
			premium);
		if (list.error != Ui::PreparedList::Error::None) {
			LogDiag(u"preparing failed"_q);
			continue;
		}
		controller->session().api().sendFiles(
			std::move(list),
			SendMediaType::File,
			nullptr,
			Api::SendAction(thread, options));
		++sent;
	}
	LogDiag(u"sent directly to "_q + QString::number(sent) + u" chat(s)"_q);
}

void ShowSharePicker(
		not_null<Window::SessionController*> controller,
		const QStringList &paths) {
	LogDiag(u"showing picker for "_q + QString::number(paths.size())
		+ u" file(s)"_q);
	const auto files = std::make_shared<QStringList>(paths);
	const auto box = std::make_shared<base::weak_qptr<Ui::BoxContent>>();
	const auto submit = [=](
			std::vector<not_null<Data::Thread*>> &&result,
			Fn<bool()> checkPaid,
			TextWithTags &&comment,
			Api::SendOptions options,
			Data::ForwardOptions forwardOptions) {
		if (result.empty()) {
			return;
		}
		if (*box) {
			(*box)->closeBox();
		}
		if (result.size() > 1) {
			SendSharedFilesDirectly(controller, result, paths, options);
		} else {
			SendSharedFiles(controller, result.front(), paths);
		}
	};
	*box = controller->uiShow()->show(
		Box<ShareBox>(ShareBox::Descriptor{
			.session = &controller->session(),
			.countMessagesCallback = [=](const TextWithTags &) {
				return int(files->size());
			},
			.submitCallback = submit,
			.filterCallback = [=](not_null<Data::Thread*> thread) {
				return Data::CanSendAnyOf(
					thread,
					Data::FilesSendRestrictions());
			},
		}),
		Ui::LayerOption::KeepOther,
		anim::type::normal);
}

void ShowSharedFiles(const QStringList &paths) {
	const auto window = Core::App().activeWindow();
	const auto controller = window ? window->sessionController() : nullptr;
	if (!controller) {
		LogDiag(u"no active window"_q);
		return;
	}
	ShowSharePicker(controller, paths);
	if (window) {
		window->activate();
	}
}

bool HandlePlatformEvent(const QJsonObject &event) {
	if (event.value(u"type"_q).toString() != u"files.share"_q) {
		return false;
	}
	auto paths = QStringList();
	const auto list = event.value(u"paths"_q).toArray();
	for (const auto &value : list) {
		const auto path = value.toString();
		if (!path.isEmpty()) {
			paths.push_back(path);
		}
	}
	if (paths.isEmpty()) {
		LOG(("File Share Error: no paths in platform event."));
		return true;
	}
	LOG(("File Share: opening %1 file(s).").arg(paths.size()));
	crl::on_main([paths = std::move(paths)] {
		ShowSharedFiles(paths);
	});
	return true;
}

char HandlerToken = 0;

} // namespace

void SetupFileShareHandler() {
	AddPlatformEventHandler(&HandlerToken, HandlePlatformEvent);
}

} // namespace Platform
