"""Run the Lua 5.1 suite on Windows with Lupa, or use lua5.1 directly on Linux."""
from pathlib import Path
import os
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
lua = LuaRuntime(unpack_returned_tuples=True)
paths = list((ROOT / "LuaMenu/widgets/chobby/multiserver").glob("*.lua"))
paths += [ROOT / path for path in (
    "LuaMenu/widgets/gui_multiserver_browser.lua",
    "LuaMenu/widgets/gui_download_window.lua",
    "LuaMenu/widgets/gui_community_window.lua",
    "LuaMenu/widgets/chobby/utilities/community_theme.lua",
    "LuaMenu/widgets/chobby/components/console.lua",
    "LuaMenu/widgets/chobby/components/home_dashboard.lua",
    "LuaMenu/widgets/chobby/components/player_profile.lua",
    "LuaMenu/widgets/chobby/components/player_profile_model.lua",
    "LuaMenu/widgets/gui_replay_handler.lua",
    "LuaMenu/widgets/gui_settings_window.lua",
    "LuaMenu/widgets/gui_user_status_panel.lua",
    "libs/chiliui/chili/headers/skinutils.lua",
    "LuaMenu/widgets/chobby/components/submenu_handler.lua",
    "LuaMenu/widgets/chobby/components/tab_panel_handler.lua",
    "LuaMenu/widgets/chobby/i18n/chililobby.lua",
    "LuaMenu/widgets/chili/skins/Armada Blues/skin.lua",
    "LuaMenu/configs/multiserver_defaults.lua",
    "LuaMenu/widgets/chobby/components/configuration.lua",
    "LuaMenu/widgets/chobby/components/login_window.lua",
    "LuaMenu/widgets/chobby/components/battle/battle_list_window.lua",
    "LuaMenu/widgets/gui_login_window.lua",
    "LuaMenu/widgets/api_analytics.lua",
    "LuaMenu/widgets/sl_loopback.lua",
    "LuaMenu/widgets/api_rapid_pool_cache.lua",
    "LuaMenu/widgets/chobby/components/chat_windows.lua",
    "LuaMenu/widgets/chobby/components/interface_root.lua",
    "libs/liblobby/luamenu/widgets/api_lobby.lua",
    "libs/liblobby/lobby/interface.lua",
)]
compile_lua = lua.eval("function(source, name) assert(loadstring(source, name)) end")
for path in paths:
    compile_lua(path.read_text(encoding="utf-8"), str(path.relative_to(ROOT)))
print(f"PASS: Lua 5.1 syntax for {len(paths)} production files", flush=True)
for suite in sorted((ROOT / "tests").glob("*_spec.lua")):
    LuaRuntime(unpack_returned_tuples=True).execute(suite.read_text(encoding="utf-8"))
