#include "fake.h"

#include <stdexcept>
#include <boost/asio/post.hpp>
#include <boost/asio/use_awaitable.hpp>
using namespace setup;

FakeMachine setup::g_Machine;

namespace {
	// lets everything else which is ready run first, like a real wait would
	task<void> yield()
	{
		co_await boost::asio::post(boost::asio::use_awaitable);
	}

	void call(const std::string& name)
	{
		g_Machine.calls.push_back(name);
		auto failure = g_Machine.failures.find(name);
		if (failure != g_Machine.failures.end() && failure->second > 0) {
			--failure->second;
			throw std::runtime_error{ name + " failed" };
		}
	}

	void show(Page page, bool nextEnabled)
	{
		g_Machine.pages.push_back(page);
		g_Machine.busy = false;
		g_Machine.busy_label.clear();
		g_Machine.next_enabled = nextEnabled;
	}

	bool deliverable(const FakeMachine::Action& action)
	{
		using Kind = Event::Kind;
		if (action.when && !action.when(g_Machine))
			return false;

		auto page = g_Machine.pages.empty() ? Page::welcome : g_Machine.pages.back();
		switch (action.kind) {
		case Kind::close:
			return true;
		case Kind::next:
			return !g_Machine.busy && g_Machine.next_enabled;
		case Kind::back:
			return !g_Machine.busy && (page == Page::disc || page == Page::existing || page == Page::patches || (page == Page::keys && g_Machine.back));
		case Kind::voice_setup:
		case Kind::verify:
			return !g_Machine.busy && page == Page::launcher;
		case Kind::options_edited:
		case Kind::mods_folder:
		case Kind::demos_folder:
		case Kind::other_url:
		case Kind::other_file:
			return !g_Machine.busy && page == Page::launcher;
		case Kind::activated:
			return true;
		case Kind::microphone:
		case Kind::voice_skip:
			return page == Page::voice;
		case Kind::disc_chosen:
			return !g_Machine.busy && page == Page::disc;
		case Kind::existing:
			return !g_Machine.busy && page == Page::welcome;
		case Kind::folder_chosen:
			return !g_Machine.busy && page == Page::existing;
		case Kind::patch141_chosen:
		case Kind::patch150_chosen:
			return page == Page::patches;
		case Kind::keys_edited:
			return page == Page::keys;
		}

		return false;
	}
}

#ifndef SETUP_REAL_WINDOW
struct Window::Impl {};

Window::Window(boost::asio::io_context&)
{
}

Window::~Window() = default;

Page Window::Shown() const { return g_Machine.pages.empty() ? Page::welcome : g_Machine.pages.back(); }

void Window::Run()
{
}

void Window::Close()
{
	g_Machine.closed = true;
}

task<Event> Window::WaitForEvent()
{
	// a script which never becomes deliverable is a test (or an application) which hangs: fail instead
	for (auto i = 0; i < 10000; ++i) {
		if (!g_Machine.script.empty() && ::deliverable(g_Machine.script.front())) {
			auto action = g_Machine.script.front();
			g_Machine.script.pop_front();
			if (action.kind == Event::Kind::keys_edited)
				g_Machine.keys = action.keys;
			else if (action.kind == Event::Kind::options_edited)
				g_Machine.edited_options = action.options;

			co_return Event{ action.kind, action.path };
		}

		co_await ::yield();
	}

	// what the window looked like helps to find the action which never became possible
	auto state = "page " + std::to_string(g_Machine.pages.empty() ? -1 : int(g_Machine.pages.back()))
		+ (g_Machine.busy ? ", busy" : "") + (g_Machine.next_enabled ? ", default button enabled" : ", default button disabled")
		+ ", " + std::to_string(g_Machine.script.size()) + " actions left";
	if (!g_Machine.script.empty())
		state += ", next action " + std::to_string(int(g_Machine.script.front().kind));

	++g_Machine.stuck;
	throw std::logic_error{ "the script is stuck (" + state + ")" };
}

void Window::ShowWelcome()
{
	::show(Page::welcome, true);
}

void Window::ShowDisc()
{
	::show(Page::disc, true);
}

void Window::ShowPatches(bool included141)
{
	::show(Page::patches, false);
	g_Machine.included141 = included141;
}

void Window::ShowKeys(bool deluxe, bool back)
{
	::show(Page::keys, false);
	g_Machine.deluxe_keys = deluxe;
	g_Machine.back = back;
	g_Machine.key_status.clear();
}

void Window::ShowExisting()
{
	::show(Page::existing, true);
}

void Window::ShowInstall(bool linked)
{
	// the default button is Cancel
	::show(Page::install, true);
	g_Machine.status.clear();
	g_Machine.linked_install = linked;
}

void Window::ShowVoice(const assistant::VoiceSettings&, bool)
{
	::show(Page::voice, true);
	g_Machine.microphone_status.reset();
}

bool Window::LauncherRequested() const
{
	return g_Machine.option_key_held;
}

void Window::ShowLauncher(const LaunchOptions& options, const std::vector<Mod>& mods, bool clientPresent, const std::string& note)
{
	::show(Page::launcher, clientPresent);
	g_Machine.shown_options = options;
	g_Machine.shown_mods = mods;
	g_Machine.edited_options.reset();
	g_Machine.launcher_note = note;
}

void Window::SetBusy(const std::string& label)
{
	g_Machine.busy = true;
	g_Machine.busy_label = label;
	g_Machine.busy_labels.push_back(label);
}

void Window::EnableNext(bool enabled)
{
	g_Machine.next_enabled = enabled;
}

LaunchOptions Window::Options() const
{
	return g_Machine.edited_options.value_or(g_Machine.shown_options);
}

void Window::SetCommandLine(const std::string& line)
{
	g_Machine.command_line = line;
}

void Window::SetDemos(const std::vector<std::filesystem::path>& demos)
{
	g_Machine.shown_demos = demos;
}

void Window::SetProviders(const std::map<std::string, ProviderServices>& kept)
{
	g_Machine.shown_kept = kept;
}

void Window::ShowProvider(const std::string& online, const std::string& source, const std::string& url, const ProviderServices& services)
{
	auto options = Options();
	options.online = online;
	options.provider = services;
	options.other_source = source;
	if (online == "other")
		options.other_url = url;
	g_Machine.edited_options = options;
	g_Machine.shown_provider = services;
	g_Machine.shown_provider_online = online;
	g_Machine.shown_provider_source = source;
}

task<std::string> Window::Download(std::string url)
{
	co_await ::yield();
	::call("download " + url);
	auto found = g_Machine.downloads.find(url);
	if (found == g_Machine.downloads.end())
		throw std::runtime_error{ "The address could not be reached." };
	co_return found->second;
}

void Window::SetPatch(PatchSlot slot, PatchStatus status, double)
{
	g_Machine.patches[slot] = status;
}

KeyEntry Window::Keys() const
{
	return g_Machine.keys;
}

void Window::ClearKeys()
{
	g_Machine.keys = {};
	g_Machine.shared_key = false;
}

void Window::SetKeyStatus(KeyEdition row, KeyStatus status)
{
	g_Machine.key_status[row] = status;
}

void Window::ShareKey(bool shared)
{
	if (shared)
		g_Machine.keys.special_forces_key = g_Machine.keys.key;
	else if (g_Machine.shared_key)
		g_Machine.keys.special_forces_key.clear();
	g_Machine.shared_key = shared;
}

void Window::SetProgress(const Progress& progress)
{
	if (g_Machine.phases.empty() || g_Machine.phases.back() != progress.phase)
		g_Machine.phases.push_back(progress.phase);
}

void Window::SetStatus(const std::string& text)
{
	g_Machine.status = text;
}

assistant::VoiceSettings Window::Voice() const
{
	return { 1.0, 0.5, 0.2, true };
}

void Window::SetMicrophone(MicrophoneStatus status)
{
	g_Machine.microphone_status = status;
}

void Window::SetLevel(double peak)
{
	g_Machine.levels.push_back(peak);
}

void Window::Message(const std::string& title, const std::string& detail)
{
	g_Machine.messages.push_back(title + ": " + detail);
}

void Window::Reveal(const std::filesystem::path& directory)
{
	g_Machine.revealed.push_back(directory);
	// the user drops a mod into the folder which just opened
	g_Machine.mods.insert(g_Machine.mods.end(), g_Machine.dropped_mods.begin(), g_Machine.dropped_mods.end());
	g_Machine.dropped_mods.clear();
}

#endif

Installer::Installer(Worker& worker, std::filesystem::path support, std::filesystem::path manifests)
	: m_Worker{ worker }, m_Support{ std::move(support) }, m_Manifests{ std::move(manifests) }
{
}

task<DiscEdition> Installer::CheckDisc(std::filesystem::path disc)
{
	::call("check-disc");
	co_await ::yield();
	auto known = g_Machine.discs.find(disc.filename().string());
	if (known == g_Machine.discs.end())
		throw std::runtime_error{ "This disc does not contain supported Battlefield 2 content." };

	co_return known->second;
}

task<void> Installer::CheckPatch(std::filesystem::path patch, PatchSlot slot, std::shared_ptr<std::atomic<bool>> cancelled, std::function<void(double)> progress, bool included)
{
	::call(slot == PatchSlot::Patch141 ? "check-patch141" : "check-patch150");
	co_await ::yield();
	progress(0.5);
	co_await ::yield();
	if (*cancelled)
		throw std::runtime_error{ "Cancelled; setup can resume" };
	else if (included ? slot != PatchSlot::Patch141 || !g_Machine.discs.contains(patch.filename().string()) || g_Machine.discs.at(patch.filename().string()) != DiscEdition::Complete
		: patch.filename().string() != (slot == PatchSlot::Patch141 ? g_Machine.patch141 : g_Machine.patch150))
		throw std::runtime_error{ "The selected file does not match the official patch." };
}

task<Installation> Installer::Install(Media media, bool specialForces, std::function<void(const Progress&)> progress)
{
	m_Cancelled = false;
	for (auto phase : { "inputs", "disc", "patch141", "overlay150", "verify" }) {
		progress(Progress{ phase });
		co_await ::yield();
		if (m_Cancelled)
			throw std::runtime_error{ "Cancelled; setup can resume" };
	}

	::call("install");
	g_Machine.installed_media = media;
	g_Machine.installed_special_forces = specialForces;
	auto edition = installedEdition(media.edition, specialForces);
	g_Machine.installed = Installation{ "GameData/1.50-1", edition };
	co_return *g_Machine.installed;
}

task<DiscEdition> Installer::CheckExisting(std::filesystem::path folder)
{
	::call("check-existing");
	co_await ::yield();
	auto known = g_Machine.existing_folders.find(folder.filename().string());
	if (known == g_Machine.existing_folders.end())
		throw std::runtime_error{ "This folder is not a Battlefield 2 installation: it has no mods/bf2/mod.desc." };

	co_return known->second;
}

task<LinkResult> Installer::Link(std::filesystem::path folder, DiscEdition edition, std::function<void(const Progress&)> progress)
{
	m_Cancelled = false;
	progress(Progress{ "verify" });
	co_await ::yield();
	if (m_Cancelled)
		throw std::runtime_error{ "Cancelled" };

	::call("link");

	g_Machine.linked_folder = folder;
	g_Machine.installed = Installation{ "GameData/1.50-2", edition, folder };
	co_return LinkResult{ *g_Machine.installed, g_Machine.linked_scripts, 0 };
}

Installation Installer::Current() const
{
	return g_Machine.installed.value();
}

task<std::optional<Installation>> Installer::QuickCheck()
{
	::call("quick-check");
	co_await ::yield();
	if (g_Machine.quick_record && g_Machine.installed)
		co_return g_Machine.installed;

	co_return std::nullopt;
}

task<Installation> Installer::Verify()
{
	m_Cancelled = false;
	co_await ::yield();
	if (m_Cancelled)
		throw std::runtime_error{ "Cancelled; setup can resume" };

	::call("verify");
	co_return g_Machine.installed.value();
}

void Installer::Cancel()
{
	g_Machine.calls.push_back("cancel");
	m_Cancelled = true;
}

Store::Store(std::filesystem::path support, std::filesystem::path profileHome)
	: m_Support{ std::move(support) }, m_ProfileHome{ std::move(profileHome) }
{
}

bool Store::HasInstallation() const
{
	return g_Machine.installed.has_value();
}

bool Store::ValidKey(KeyEdition edition, const std::string& key) const
{
	return g_Machine.shared_keys.contains(key) || (edition == KeyEdition::BF2 ? g_Machine.valid_keys : g_Machine.valid_special_forces_keys).contains(key);
}

bool Store::SharedKey(const std::string& key) const
{
	return g_Machine.shared_keys.contains(key);
}

bool Store::HasKeys(DiscEdition) const
{
	return g_Machine.keys_stored;
}

void Store::SaveKeys(const KeyEntry& keys)
{
	::call("save-keys");
	g_Machine.saved_keys = keys;
	g_Machine.keys_stored = true;
}

std::vector<std::filesystem::path> Store::Demos(const Installation&)
{
	return g_Machine.demos;
}

std::filesystem::path Store::DemosFolder(const Installation&)
{
	::call("demos-folder");
	return "Demos";
}

std::filesystem::path Store::ModLibrary()
{
	return "CustomMods";
}

std::vector<Mod> Store::Mods(const Installation&)
{
	++g_Machine.mod_lookups;
	return g_Machine.mods;
}

LaunchOptions Store::LoadLaunch() const
{
	// as the real one: a preset's services, or the kept file of the other provider; the folder the game reads them in
	auto options = g_Machine.stored_launch;
	if (auto preset = provider_preset(options.online))
		options.provider = parse_provider(preset->json);
	else if (auto kept = g_Machine.kept_providers.find(options.online); provider_online(options.online) && kept != g_Machine.kept_providers.end())
		options.provider = parse_provider(kept->second);
	options.provider_folder = "/support/Setup";
	return options;
}

void Store::SaveLaunch(const LaunchOptions& options)
{
	::call("save-launch");
	g_Machine.stored_launch = options;
}

ProviderServices Store::ImportProvider(const std::string& online, const std::filesystem::path& file)
{
	::call("import-provider");
	auto found = g_Machine.provider_files.find(file.string());
	if (found == g_Machine.provider_files.end())
		throw std::runtime_error{ "The provider file cannot be read." };

	return KeepProvider(online, found->second);
}

ProviderServices Store::KeepProvider(const std::string& online, const std::string& json)
{
	auto services = parse_provider(json);
	g_Machine.kept_providers[online] = json;
	return services;
}

std::map<std::string, ProviderServices> Store::KeptProviders() const
{
	auto kept = std::map<std::string, ProviderServices>{};
	for (const auto& [online, json] : g_Machine.kept_providers)
		kept[online] = parse_provider(json);
	return kept;
}

assistant::VoiceSettings Store::LoadVoice() const
{
	return {};
}

void Store::SaveVoice(const assistant::VoiceSettings& settings)
{
	::call("save-voice");
	g_Machine.saved_voice = settings;
}

bool Store::ProfilesExist() const
{
	return g_Machine.profiles_exist;
}

struct Client::Impl {};

Client::Client(ClientLayout, std::filesystem::path, std::filesystem::path)
{
}

Client::~Client() = default;

bool Client::Present() const
{
	return g_Machine.client_present;
}

task<int> Client::Run(const Installation&, LaunchOptions options)
{
	::call("run-client");
	++g_Machine.client_runs;
	g_Machine.client_options = options;
	g_Machine.client_running = true;
	// the game runs for a moment, long enough for the user to try to close the window
	for (auto i = 0; i < 5; ++i)
		co_await ::yield();

	g_Machine.client_running = false;
	co_return g_Machine.client_status;
}

struct Microphone::Impl {};

Microphone::Microphone(bool)
{
}

Microphone::~Microphone() = default;

bool Microphone::Allowed() const
{
	return g_Machine.microphone_allowed;
}

MicrophoneAccess Microphone::Access() const
{
	return g_Machine.microphone;
}

task<bool> Microphone::Request()
{
	::call("request-microphone");
	co_await ::yield();
	g_Machine.microphone = g_Machine.microphone_granted_on_request ? MicrophoneAccess::granted : MicrophoneAccess::denied;
	co_return g_Machine.microphone_granted_on_request;
}

void Microphone::OpenSystemSettings()
{
	g_Machine.calls.push_back("open-system-settings");
}

bool Microphone::Start(std::function<void(double)> level)
{
	g_Machine.calls.push_back("start-microphone");
	if (g_Machine.failures["start-microphone"] > 0) {
		--g_Machine.failures["start-microphone"];
		return false;
	}
	if (!g_Machine.input_device)
		return false;

	g_Machine.metering = true;
	level(0.25);
	return true;
}

void Microphone::Stop()
{
	g_Machine.metering = false;
}

void Microphone::OnError(std::function<void()>) {}
