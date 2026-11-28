/*
This file is part of Telegram Desktop,
the official desktop application for the Telegram messaging service.

For license and copyright information please follow this link:
https://github.com/telegramdesktop/tdesktop/blob/master/LEGAL
*/
#include "platform/ohos/stall_watch.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QEvent>
#include <QtCore/QTimer>
#include <QtCore/QtDebug>
#include <QtGui/QPaintEvent>

#include <atomic>
#include <chrono>
#include <thread>

namespace Platform {
namespace {

constexpr auto kProbeInterval = std::chrono::milliseconds(15);
constexpr auto kHeartbeatInterval = 5; // ms
constexpr auto kStallThreshold = 40; // ms
constexpr auto kReportGap = 250; // ms

struct Probe {
	std::atomic<const char*> className = nullptr;
	std::atomic<int> type = 0;
	std::atomic<int> width = 0;
	std::atomic<int> height = 0;
	std::atomic<long long> heartbeat = 0;
};

Probe &Instance() {
	static auto result = Probe();
	return result;
}

[[nodiscard]] long long Now() {
	return std::chrono::duration_cast<std::chrono::nanoseconds>(
		std::chrono::steady_clock::now().time_since_epoch()).count();
}

class Filter final : public QObject {
protected:
	bool eventFilter(QObject *object, QEvent *event) override {
		auto &probe = Instance();
		probe.className.store(
			object->metaObject()->className(),
			std::memory_order_relaxed);
		probe.type.store(int(event->type()), std::memory_order_relaxed);
		if (event->type() == QEvent::Paint) {
			const auto rect = static_cast<QPaintEvent*>(event)->rect();
			probe.width.store(rect.width(), std::memory_order_relaxed);
			probe.height.store(rect.height(), std::memory_order_relaxed);
		} else if (event->type() == QEvent::Resize) {
			const auto size = static_cast<QResizeEvent*>(event)->size();
			probe.width.store(size.width(), std::memory_order_relaxed);
			probe.height.store(size.height(), std::memory_order_relaxed);
		} else {
			probe.width.store(0, std::memory_order_relaxed);
			probe.height.store(0, std::memory_order_relaxed);
		}
		return false;
	}
};

} // namespace

void SetupStallWatch() {
	static auto started = false;
	if (started) {
		return;
	}
	started = true;

	auto &probe = Instance();
	probe.heartbeat.store(Now(), std::memory_order_relaxed);

	qApp->installEventFilter(new Filter());

	auto *heartbeat = new QTimer(qApp);
	heartbeat->setTimerType(Qt::PreciseTimer);
	heartbeat->setInterval(kHeartbeatInterval);
	QObject::connect(heartbeat, &QTimer::timeout, qApp, [&probe] {
		probe.heartbeat.store(Now(), std::memory_order_relaxed);
	});
	heartbeat->start();

	std::thread([&probe] {
		auto lastReport = 0LL;
		while (true) {
			std::this_thread::sleep_for(kProbeInterval);
			const auto now = Now();
			const auto age = (now - probe.heartbeat.load()) / 1000000;
			if (age < kStallThreshold) {
				continue;
			} else if (now / 1000000 - lastReport < kReportGap) {
				continue;
			}
			lastReport = now / 1000000;
			const auto name = probe.className.load();
			const auto width = probe.width.load();
			const auto height = probe.height.load();
			qWarning().nospace()
				<< "OHOS-STALL blocked " << age << "ms, last event: "
				<< (name ? name : "<none>")
				<< " type=" << probe.type.load()
				<< (width ? " size=" + QString::number(width)
					+ "x" + QString::number(height) : QString());
		}
	}).detach();
}

} // namespace Platform
