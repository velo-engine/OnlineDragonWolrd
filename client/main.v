module main

import os
import src
import velo.app
import velo.core
import velo.render3d

// Dragon World Online — client.
//   velo run                                   desktop, server ws://127.0.0.1:7350/ws
//   velo run . --server ws://host:7350/ws      another server (or DRAGON_SERVER=...)
//   velo run . --debug                         stats overlay (F3 toggles it)
//   velo run . --name Bao --auto               log in as "Bao" and let the dragon walk around by itself (demo/test)
//   velo run android | ios-sim                 phones (the server address is saved from the login screen)
fn main() {
	assets_dir := os.join_path(os.dir(@FILE), 'assets')
	src.configure(os.args)
	mut game := app.new(
		title:      'Dragon World Online'
		app_id:     'dragon-world-online'
		assets_dir: assets_dir
		scene:      'scenes/main.scene'
		width:      540 // portrait design resolution
		height:     960
		scale_mode: 'expand'
		window_width:  450
		window_height: 800
		font_path:  os.join_path(assets_dir, 'fonts', 'Nunito-Multilingual.ttf')
		background: core.rgba(120, 170, 220, 255)
	) or {
		eprintln(err)
		exit(1)
	}
	src.set_renderer(render3d.install(mut game))
	src.register_components(mut game.registry)
	game.run()
}
