// PROTOTYPE: a small gallery of generative studies.
package main

import "core:math"
import rl "vendor:raylib"

WIDTH  :: 1280
HEIGHT :: 720

Screen :: enum {
	HOME,
	LIFE,
	BOIDS,
	CHAOS,
}

CELL_SIZE :: 13
GRID_W    :: 96
GRID_H    :: 50
GRID_X    :: 16
GRID_Y    :: 16

Cell :: struct {
	alive: bool,
	age:   int,
}

Stage :: struct {
	name:  cstring,
	color: rl.Color,
}

STAGES := [?]Stage{
	{"seed",       {190, 153, 72, 255}},
	{"sprout",     {104, 139, 111, 255}},
	{"bud",        {101, 132, 151, 255}},
	{"bloom",      {173, 104, 112, 255}},
	{"full bloom", {184, 121, 76, 255}},
	{"dusk",       {116, 99, 132, 255}},
}

cells: [GRID_H][GRID_W]Cell
echoes: [GRID_H][GRID_W]f32
generation: int
garden_seed: u32 = 1

BOID_COUNT      :: 7000
TRAIL_LENGTH    :: 5
WORLD_RADIUS    :: 14.0
NEIGHBOR_RADIUS :: 3.0
GRID_CELL_SIZE  :: NEIGHBOR_RADIUS / 2
GRID_DIMENSION  :: 24
GRID_MINIMUM    :: -18.0
GRID_CELL_COUNT :: GRID_DIMENSION * GRID_DIMENSION * GRID_DIMENSION
MAX_NEIGHBORS   :: 32

GRID_OFFSETS := [?]int{0, 1, -1, 2, -2}

Boid :: struct {
	position: rl.Vector3,
	velocity: rl.Vector3,
	trail:    [TRAIL_LENGTH]rl.Vector3,
}

Attractor :: enum {
	LORENZ,
	ROSSLER,
	AIZAWA,
}

CHAOS_COUNT        :: 260
CHAOS_TRAIL_LENGTH :: 52

Chaos_Particle :: struct {
	position: rl.Vector3,
	trail:    [CHAOS_TRAIL_LENGTH]rl.Vector3,
}

BOID_COLORS := [?]rl.Color{
	{58, 58, 56, 255},
	{91, 103, 108, 255},
	{128, 103, 94, 255},
	{143, 119, 73, 255},
	{105, 95, 113, 255},
}

boids: [BOID_COUNT]Boid
grid_heads: [GRID_CELL_COUNT]int
grid_next: [BOID_COUNT]int
boid_seed: u32 = 10
boid_paused: bool
camera_yaw: f32 = 0.7
camera_pitch: f32 = 0.3
camera_distance: f32 = 29

chaos_particles: [CHAOS_COUNT]Chaos_Particle
current_attractor := Attractor.LORENZ
chaos_paused: bool
chaos_seed: u32 = 100

canvas_scale: f32 = 1
canvas_offset: rl.Vector2

update_canvas_layout :: proc() {
	window_width := f32(rl.GetScreenWidth())
	window_height := f32(rl.GetScreenHeight())
	canvas_scale = min(window_width / f32(WIDTH), window_height / f32(HEIGHT))
	canvas_offset = {
		(window_width - f32(WIDTH) * canvas_scale) * 0.5,
		(window_height - f32(HEIGHT) * canvas_scale) * 0.5,
	}
}

canvas_mouse_position :: proc() -> rl.Vector2 {
	mouse := rl.GetMousePosition()
	return {
		(mouse.x - canvas_offset.x) / canvas_scale,
		(mouse.y - canvas_offset.y) / canvas_scale,
	}
}

canvas_mouse_delta :: proc() -> rl.Vector2 {
	delta := rl.GetMouseDelta()
	return {delta.x / canvas_scale, delta.y / canvas_scale}
}

clamp01 :: proc(value: f32) -> f32 {
	return min(max(value, 0), 1)
}

fade :: proc(color: rl.Color, alpha: f32) -> rl.Color {
	return {color[0], color[1], color[2], u8(clamp01(alpha) * f32(color[3]))}
}

random01 :: proc(seed: u32) -> f32 {
	x := seed
	x ~= x >> 16
	x *= 0x7feb352d
	x ~= x >> 15
	x *= 0x846ca68b
	x ~= x >> 16
	return f32(x & 0xffff) / 65535.0
}

v3_add :: proc(a, b: rl.Vector3) -> rl.Vector3 {
	return {a.x + b.x, a.y + b.y, a.z + b.z}
}

v3_sub :: proc(a, b: rl.Vector3) -> rl.Vector3 {
	return {a.x - b.x, a.y - b.y, a.z - b.z}
}

v3_scale :: proc(value: rl.Vector3, scalar: f32) -> rl.Vector3 {
	return {value.x * scalar, value.y * scalar, value.z * scalar}
}

v3_length_squared :: proc(value: rl.Vector3) -> f32 {
	return value.x * value.x + value.y * value.y + value.z * value.z
}

v3_length :: proc(value: rl.Vector3) -> f32 {
	return math.sqrt(v3_length_squared(value))
}

v3_normalize :: proc(value: rl.Vector3) -> rl.Vector3 {
	length := v3_length(value)
	if length < 0.0001 {
		return {}
	}
	return v3_scale(value, 1 / length)
}

v3_limit :: proc(value: rl.Vector3, maximum: f32) -> rl.Vector3 {
	length_squared := v3_length_squared(value)
	if length_squared > maximum * maximum {
		return v3_scale(v3_normalize(value), maximum)
	}
	return value
}

stage_index :: proc(age: int) -> int {
	switch age {
	case 1:       return 0
	case 2:       return 1
	case 3:       return 2
	case 4 ..= 6: return 3
	case 7 ..= 10:return 4
	case:         return 5
	}
}

plant :: proc(x, y: int, age := 1) {
	if x < 0 || x >= GRID_W || y < 0 || y >= GRID_H {
		return
	}
	cells[y][x] = {true, age}
	echoes[y][x] = 0
}

clear_garden :: proc() {
	for y in 0 ..< GRID_H {
		for x in 0 ..< GRID_W {
			cells[y][x] = {}
			echoes[y][x] = 0
		}
	}
	generation = 0
}

seed_garden :: proc() {
	clear_garden()
	garden_seed += 1

	// Four-way symmetry gives the random opening state a botanical structure.
	for y in 4 ..< GRID_H / 2 {
		for x in 10 ..< GRID_W / 2 {
			dx := (f32(x) - f32(GRID_W) * 0.5) / 38.0
			dy := (f32(y) - f32(GRID_H) * 0.5) / 21.0
			distance := math.sqrt(dx * dx + dy * dy)
			seed := garden_seed * 100003 + u32(y * GRID_W + x)
			density := 0.12 + (1 - distance) * 0.08
			if distance < 0.92 && random01(seed) < density {
				plant(x, y)
				plant(GRID_W - 1 - x, y)
				plant(x, GRID_H - 1 - y)
				plant(GRID_W - 1 - x, GRID_H - 1 - y)
			}
		}
	}

	// A few dependable motifs keep the garden moving if the random field settles.
	glider := [5][2]int{{0, 1}, {1, 2}, {2, 0}, {2, 1}, {2, 2}}
	for point in glider {
		plant(6 + point.x, 5 + point.y)
		plant(GRID_W - 9 + point.x, GRID_H - 8 + point.y)
	}
}

living_neighbors :: proc(x, y: int) -> int {
	count := 0
	for dy in -1 ..= 1 {
		for dx in -1 ..= 1 {
			if dx == 0 && dy == 0 {
				continue
			}
			nx := (x + dx + GRID_W) % GRID_W
			ny := (y + dy + GRID_H) % GRID_H
			if cells[ny][nx].alive {
				count += 1
			}
		}
	}
	return count
}

evolve :: proc() {
	next: [GRID_H][GRID_W]Cell
	for y in 0 ..< GRID_H {
		for x in 0 ..< GRID_W {
			cell := cells[y][x]
			neighbors := living_neighbors(x, y)
			if cell.alive && (neighbors == 2 || neighbors == 3) {
				next[y][x] = {true, min(cell.age + 1, 999)}
			} else if !cell.alive && neighbors == 3 {
				next[y][x] = {true, 1}
			} else {
				next[y][x] = {false, cell.age}
				if cell.alive {
					echoes[y][x] = 1
				}
			}
		}
	}
	cells = next
	generation += 1
}

living_count :: proc() -> int {
	count := 0
	for row in cells {
		for cell in row {
			if cell.alive {
				count += 1
			}
		}
	}
	return count
}

draw_background :: proc(time: f32) {
	rl.ClearBackground({246, 245, 240, 255})
	rl.DrawRectangleGradientV(0, 0, WIDTH, HEIGHT, {252, 251, 247, 255}, {235, 234, 228, 255})

	for i in 0 ..< 70 {
		seed := u32(i * 97 + 19)
		x := i32(random01(seed) * WIDTH)
		y := i32(random01(seed + 1) * HEIGHT)
		pulse := 0.05 + (math.sin(time * 0.35 + f32(i)) + 1) * 0.025
		rl.DrawCircle(x, y, 0.5 + random01(seed + 2), fade({72, 70, 65, 255}, pulse))
	}
}

draw_life_cell :: proc(center: rl.Vector2, age: int, time: f32, seed: int) {
	stage := stage_index(age)
	color := STAGES[stage].color
	pulse := math.sin(time * 1.8 + random01(u32(seed) + 71) * math.TAU) * 0.3
	radius := 2.8 + f32(stage) * 0.16 + pulse
	rl.DrawCircleV(center, radius, color)
}

draw_garden :: proc(time, dt: f32) {
	for y in 0 ..< GRID_H {
		for x in 0 ..< GRID_W {
			center := rl.Vector2{
				f32(GRID_X + x * CELL_SIZE) + f32(CELL_SIZE) * 0.5,
				f32(GRID_Y + y * CELL_SIZE) + f32(CELL_SIZE) * 0.5,
			}
			cell := cells[y][x]
			if cell.alive {
				draw_life_cell(center, cell.age, time, y * GRID_W + x)
			} else if echoes[y][x] > 0 {
				color := STAGES[stage_index(max(cell.age, 1))].color
				rl.DrawCircleV(center, 0.8 + echoes[y][x] * 1.5, fade(color, echoes[y][x] * 0.10))
				echoes[y][x] = max(0, echoes[y][x] - dt * 0.32)
			}
		}
	}
}

draw_life_header :: proc(paused: bool) {
	rl.DrawRectangleGradientV(0, 0, WIDTH, 77, {252, 251, 247, 240}, {252, 251, 247, 0})
	rl.DrawText("LIFE IN BLOOM", 34, 24, 24, {25, 25, 23, 255})
	status := "growing"
	if paused {
		status = "paused"
	}
	rl.DrawText(rl.TextFormat("generation %04d  /  %04d living  /  %s", generation, living_count(), status), 34, 53, 14, {91, 89, 83, 255})

	legend_x := 650
	for stage, index in STAGES {
		x := legend_x + index * 82
		rl.DrawCircle(i32(x), 31, 4, stage.color)
		rl.DrawText(stage.name, i32(x + 10), 24, 13, fade(stage.color, 0.84))
	}
}

draw_life_footer :: proc(step_interval: f32) {
	rl.DrawRectangle(0, 674, WIDTH, 46, {250, 249, 245, 240})
	rl.DrawText("drag to plant", 34, 690, 14, {72, 71, 67, 255})
	rl.DrawText("right-drag to prune", 158, 690, 14, {72, 71, 67, 255})
	rl.DrawText("SPACE pause", 340, 690, 14, {72, 71, 67, 255})
	rl.DrawText("S step", 468, 690, 14, {72, 71, 67, 255})
	rl.DrawText("R reseed", 541, 690, 14, {72, 71, 67, 255})
	rl.DrawText("C clear", 635, 690, 14, {72, 71, 67, 255})
	rl.DrawText("UP / DOWN speed", 718, 690, 14, {72, 71, 67, 255})
	rl.DrawText(rl.TextFormat("%.1f generations / sec", 1.0 / step_interval), 1076, 690, 14, {92, 78, 101, 255})
}

edit_with_mouse :: proc() {
	mouse := canvas_mouse_position()
	x := int((mouse.x - GRID_X) / CELL_SIZE)
	y := int((mouse.y - GRID_Y) / CELL_SIZE)
	if x < 0 || x >= GRID_W || y < 0 || y >= GRID_H {
		return
	}

	if rl.IsMouseButtonDown(.LEFT) {
		plant(x, y)
	} else if rl.IsMouseButtonDown(.RIGHT) {
		if cells[y][x].alive {
			echoes[y][x] = 1
		}
		cells[y][x].alive = false
	}
}

life_card :: proc() -> rl.Rectangle {
	return {40, 246, 384, 360}
}

boids_card :: proc() -> rl.Rectangle {
	return {448, 246, 384, 360}
}

chaos_card :: proc() -> rl.Rectangle {
	return {856, 246, 384, 360}
}

home_button :: proc() -> rl.Rectangle {
	return {1162, 22, 88, 34}
}

draw_home_card :: proc(rect: rl.Rectangle, accent: rl.Color, number, title, description: cstring, time: f32, study: Screen) {
	hovered := rl.CheckCollisionPointRec(canvas_mouse_position(), rect)
	lift: f32
	if hovered {
		lift = 6
	}
	card := rect
	card.y -= lift

	rl.DrawRectangleRounded(card, 0.035, 8, {250, 249, 245, 248})
	rl.DrawRectangleRoundedLinesEx(card, 0.035, 8, 1.2, fade(accent, 0.30 + lift * 0.035))
	rl.DrawText(number, i32(card.x + 30), i32(card.y + 25), 15, fade(accent, 0.84))

	preview := rl.Rectangle{card.x + 28, card.y + 60, card.width - 56, 156}
	rl.DrawRectangleRounded(preview, 0.04, 8, {235, 234, 229, 255})
	rl.BeginScissorMode(i32(preview.x), i32(preview.y), i32(preview.width), i32(preview.height))
	if study == .BOIDS {
		for i in 0 ..< 22 {
			seed := u32(i * 83 + 41)
			start := rl.Vector2{preview.x - 20 + random01(seed) * preview.width, preview.y + random01(seed + 1) * preview.height}
			end := rl.Vector2{start.x + 65 + random01(seed + 2) * 90, start.y - 26 + random01(seed + 3) * 52}
			color := BOID_COLORS[i % len(BOID_COLORS)]
			rl.DrawLineBezier(start, end, 1.1, fade(color, 0.18))
			progress_value := time * (0.10 + random01(seed + 4) * 0.13) + random01(seed + 5)
			progress := progress_value - math.floor(progress_value)
			position := rl.Vector2{start.x + (end.x - start.x) * progress, start.y + (end.y - start.y) * progress}
			rl.DrawCircleV(position, 2.2, color)
		}
	} else if study == .CHAOS {
		center := rl.Vector2{preview.x + preview.width * 0.5, preview.y + preview.height * 0.52}
		previous := center
		x, y, z: f32 = 1, 1, 1
		for i in 0 ..< 1800 {
			dt: f32 = 0.004
			dx := 10 * (y - x)
			dy := x * (28 - z) - y
			dz := x * y - (8.0 / 3.0) * z
			x += dx * dt
			y += dy * dt
			z += dz * dt
			position := rl.Vector2{center.x + x * 9.0, center.y + (z - 25) * 6.0}
			if i > 650 {
				rl.DrawLineV(previous, position, fade(accent, 0.22))
			}
			previous = position
		}
	} else {
		for i in 0 ..< 82 {
			seed := u32(i * 59 + 7)
			x := preview.x + 18 + random01(seed) * (preview.width - 36)
			y := preview.y + 15 + random01(seed + 1) * (preview.height - 30)
			stage := int(random01(seed + 2) * f32(len(STAGES))) % len(STAGES)
			pulse := math.sin(time * 1.4 + f32(i)) * 0.35
			rl.DrawCircleV({x, y}, 2.5 + pulse, fade(STAGES[stage].color, 0.34 + random01(seed + 3) * 0.66))
		}
	}
	rl.EndScissorMode()

	rl.DrawText(title, i32(card.x + 30), i32(card.y + 244), 27, {28, 28, 26, 255})
	rl.DrawText(description, i32(card.x + 30), i32(card.y + 282), 15, {91, 89, 83, 255})
	rl.DrawText("ENTER STUDY", i32(card.x + 30), i32(card.y + 322), 14, fade(accent, 0.86))
	rl.DrawText(">", i32(card.x + card.width - 45), i32(card.y + 316), 24, fade(accent, 0.86))
}

draw_home :: proc(time: f32) {
	draw_background(time)
	rl.DrawText("A SMALL TOKEN OF THANKS", 58, 55, 16, {94, 91, 84, 255})
	rl.DrawText("GENERATIVE", 56, 91, 50, {28, 28, 26, 255})
	rl.DrawText("EXIBITS", 56, 143, 50, {28, 28, 26, 255})
	rl.DrawText("Three experiences. No fixed ending.", 674, 163, 18, {103, 100, 92, 255})
	rl.DrawLineEx({56, 215}, {1224, 215}, 1, {74, 72, 67, 80})

	draw_home_card(life_card(), STAGES[3].color, "EXIBIT 01", "LIFE IN BLOOM", "Conway's Game of Life.", time, .LIFE)
	draw_home_card(boids_card(), {62, 62, 62, 255}, "EXIBIT 02", "BOIDS: TIME IN FLIGHT", "A flock thinking together in 3D.", time, .BOIDS)
	draw_home_card(chaos_card(), {132, 91, 62, 255}, "EXIBIT 03", "ORDER IN CHAOS", "Strange attractors drawn in time.", time, .CHAOS)
	rl.DrawText("Choose a study to begin", 40, 672, 14, {93, 90, 84, 255})
}

draw_home_button :: proc() {
	rect := home_button()
	hovered := rl.CheckCollisionPointRec(canvas_mouse_position(), rect)
	color := rl.Color{250, 249, 245, 235}
	if hovered {
		color = {230, 229, 223, 250}
	}
	rl.DrawRectangleRounded(rect, 0.18, 8, color)
	rl.DrawRectangleRoundedLinesEx(rect, 0.18, 8, 1, {65, 64, 60, 120})
	rl.DrawText("HOME", i32(rect.x + 23), i32(rect.y + 10), 14, {51, 50, 47, 255})
}

init_boids :: proc() {
	boid_seed += 1
	for &boid, index in boids {
		seed := boid_seed * 9001 + u32(index * 37)
		boid.position = {
			(random01(seed) * 2 - 1) * 8,
			(random01(seed + 1) * 2 - 1) * 5,
			(random01(seed + 2) * 2 - 1) * 8,
		}
		direction := rl.Vector3{
			random01(seed + 3) * 2 - 1,
			random01(seed + 4) * 2 - 1,
			random01(seed + 5) * 2 - 1,
		}
		boid.velocity = v3_scale(v3_normalize(direction), 2.4 + random01(seed + 6) * 1.8)
		for &point in boid.trail {
			point = boid.position
		}
	}
}

steer_towards :: proc(direction, velocity: rl.Vector3, maximum_speed, maximum_force: f32) -> rl.Vector3 {
	if v3_length_squared(direction) < 0.0001 {
		return {}
	}
	desired := v3_scale(v3_normalize(direction), maximum_speed)
	return v3_limit(v3_sub(desired, velocity), maximum_force)
}

grid_coordinate :: proc(value: f32) -> int {
	coordinate := int(math.floor((value - GRID_MINIMUM) / GRID_CELL_SIZE))
	return min(max(coordinate, 0), GRID_DIMENSION - 1)
}

grid_index :: proc(x, y, z: int) -> int {
	return (z * GRID_DIMENSION + y) * GRID_DIMENSION + x
}

build_spatial_grid :: proc() {
	for &head in grid_heads {
		head = -1
	}
	for index in 0 ..< BOID_COUNT {
		position := boids[index].position
		cell := grid_index(grid_coordinate(position.x), grid_coordinate(position.y), grid_coordinate(position.z))
		grid_next[index] = grid_heads[cell]
		grid_heads[cell] = index
	}
}

update_boids :: proc(dt: f32) {
	MAXIMUM_SPEED :: 5.2
	MAXIMUM_FORCE :: 2.7
	accelerations: [BOID_COUNT]rl.Vector3
	build_spatial_grid()

	for index in 0 ..< BOID_COUNT {
		boid := &boids[index]
		alignment, cohesion, separation: rl.Vector3
		neighbors := 0
		cell_x := grid_coordinate(boid.position.x)
		cell_y := grid_coordinate(boid.position.y)
		cell_z := grid_coordinate(boid.position.z)

		for dz in GRID_OFFSETS {
			if neighbors >= MAX_NEIGHBORS { break }
			offset_z := dz
			if index & 4 != 0 { offset_z = -offset_z }
			z := cell_z + offset_z
			if z < 0 || z >= GRID_DIMENSION { continue }
			for dy in GRID_OFFSETS {
				if neighbors >= MAX_NEIGHBORS { break }
				offset_y := dy
				if index & 2 != 0 { offset_y = -offset_y }
				y := cell_y + offset_y
				if y < 0 || y >= GRID_DIMENSION { continue }
				for dx in GRID_OFFSETS {
					if neighbors >= MAX_NEIGHBORS { break }
					offset_x := dx
					if index & 1 != 0 { offset_x = -offset_x }
					x := cell_x + offset_x
					if x < 0 || x >= GRID_DIMENSION { continue }
					other_index := grid_heads[grid_index(x, y, z)]
					for other_index >= 0 && neighbors < MAX_NEIGHBORS {
						if index != other_index {
							other := &boids[other_index]
							offset := v3_sub(other.position, boid.position)
							distance_squared := v3_length_squared(offset)
							if distance_squared < NEIGHBOR_RADIUS * NEIGHBOR_RADIUS {
								alignment = v3_add(alignment, other.velocity)
								cohesion = v3_add(cohesion, other.position)
								neighbors += 1
								if distance_squared < 0.64 && distance_squared > 0.001 {
									separation = v3_sub(separation, v3_scale(offset, 1 / distance_squared))
								}
							}
						}
						other_index = grid_next[other_index]
					}
				}
			}
		}

		acceleration: rl.Vector3
		if neighbors > 0 {
			inverse := 1 / f32(neighbors)
			alignment = steer_towards(v3_scale(alignment, inverse), boid.velocity, MAXIMUM_SPEED, MAXIMUM_FORCE)
			center_direction := v3_sub(v3_scale(cohesion, inverse), boid.position)
			cohesion = steer_towards(center_direction, boid.velocity, MAXIMUM_SPEED, MAXIMUM_FORCE)
			separation = steer_towards(separation, boid.velocity, MAXIMUM_SPEED, MAXIMUM_FORCE)
			acceleration = v3_add(v3_scale(alignment, 0.82), v3_scale(cohesion, 0.66))
			acceleration = v3_add(acceleration, v3_scale(separation, 1.34))
		}

		distance := v3_length(boid.position)
		if distance > 10 {
			inward := v3_scale(v3_normalize(boid.position), -(distance - 10) * 0.72)
			acceleration = v3_add(acceleration, inward)
		}
		accelerations[index] = v3_limit(acceleration, MAXIMUM_FORCE * 1.6)
	}

	for &boid, index in boids {
		for offset in 1 ..< TRAIL_LENGTH {
			trail_index := TRAIL_LENGTH - offset
			boid.trail[trail_index] = boid.trail[trail_index - 1]
		}
		boid.velocity = v3_limit(v3_add(boid.velocity, v3_scale(accelerations[index], dt)), MAXIMUM_SPEED)
		boid.position = v3_add(boid.position, v3_scale(boid.velocity, dt))
		boid.trail[0] = boid.position
	}
}

update_orbit_camera :: proc(dt: f32) -> rl.Camera3D {
	if rl.IsMouseButtonDown(.LEFT) {
		delta := canvas_mouse_delta()
		camera_yaw -= delta.x * 0.006
		camera_pitch = min(max(camera_pitch + delta.y * 0.006, -1.15), 1.15)
	} else {
		camera_yaw += dt * 0.055
	}
	camera_distance = min(max(camera_distance - rl.GetMouseWheelMove() * 1.8, 17), 48)
	cos_pitch := math.cos(camera_pitch)
	return rl.Camera3D{
		position = {
			math.cos(camera_yaw) * cos_pitch * camera_distance,
			math.sin(camera_pitch) * camera_distance,
			math.sin(camera_yaw) * cos_pitch * camera_distance,
		},
		target = {0, 0, 0},
		up = {0, 1, 0},
		fovy = 52,
		projection = .PERSPECTIVE,
	}
}

attractor_name :: proc(attractor: Attractor) -> cstring {
	switch attractor {
	case .LORENZ: return "Lorenz attractor"
	case .ROSSLER:return "Rossler attractor"
	case .AIZAWA: return "Aizawa attractor"
	}
	return ""
}

chaos_step_size :: proc(attractor: Attractor) -> f32 {
	switch attractor {
	case .LORENZ: return 0.0028
	case .ROSSLER:return 0.014
	case .AIZAWA: return 0.0045
	}
	return 0.004
}

chaos_derivative :: proc(position: rl.Vector3, attractor: Attractor) -> rl.Vector3 {
	x, y, z := position.x, position.y, position.z
	switch attractor {
	case .LORENZ:
		return {10 * (y - x), x * (28 - z) - y, x * y - (8.0 / 3.0) * z}
	case .ROSSLER:
		return {-y - z, x + 0.2 * y, 0.2 + z * (x - 5.7)}
	case .AIZAWA:
		radius_squared := x * x + y * y
		return {
			(z - 0.7) * x - 3.5 * y,
			3.5 * x + (z - 0.7) * y,
			0.6 + 0.95 * z - z * z * z / 3 - radius_squared * (1 + 0.25 * z) + 0.1 * z * x * x * x,
		}
	}
	return {}
}

integrate_chaos :: proc(position: rl.Vector3, attractor: Attractor, step: f32) -> rl.Vector3 {
	k1 := chaos_derivative(position, attractor)
	k2 := chaos_derivative(v3_add(position, v3_scale(k1, step * 0.5)), attractor)
	k3 := chaos_derivative(v3_add(position, v3_scale(k2, step * 0.5)), attractor)
	k4 := chaos_derivative(v3_add(position, v3_scale(k3, step)), attractor)
	weighted := v3_add(k1, v3_scale(k2, 2))
	weighted = v3_add(weighted, v3_scale(k3, 2))
	weighted = v3_add(weighted, k4)
	return v3_add(position, v3_scale(weighted, step / 6))
}

chaos_world_position :: proc(position: rl.Vector3, attractor: Attractor) -> rl.Vector3 {
	switch attractor {
	case .LORENZ:
		return {position.x * 0.34, (position.z - 25) * 0.27, position.y * 0.34}
	case .ROSSLER:
		return {position.x * 0.72, (position.z - 3) * 0.72, position.y * 0.72}
	case .AIZAWA:
		return {position.x * 6.2, position.z * 6.2, position.y * 6.2}
	}
	return position
}

init_chaos :: proc(attractor: Attractor) {
	current_attractor = attractor
	chaos_seed += 1
	for &particle, index in chaos_particles {
		seed := chaos_seed * 7001 + u32(index * 43)
		switch attractor {
		case .LORENZ:
			particle.position = {
				1 + (random01(seed) - 0.5) * 0.08,
				1 + (random01(seed + 1) - 0.5) * 0.08,
				1 + (random01(seed + 2) - 0.5) * 0.08,
			}
		case .ROSSLER:
			particle.position = {
				0.1 + (random01(seed) - 0.5) * 0.03,
				(random01(seed + 1) - 0.5) * 0.03,
				(random01(seed + 2) - 0.5) * 0.03,
			}
		case .AIZAWA:
			particle.position = {
				0.1 + (random01(seed) - 0.5) * 0.02,
				(random01(seed + 1) - 0.5) * 0.02,
				(random01(seed + 2) - 0.5) * 0.02,
			}
		}

		step := chaos_step_size(attractor)
		for _ in 0 ..< 550 + index * 20 {
			particle.position = integrate_chaos(particle.position, attractor, step)
		}
		world := chaos_world_position(particle.position, attractor)
		for &point in particle.trail {
			point = world
		}
	}
}

update_chaos :: proc() {
	step := chaos_step_size(current_attractor)
	for &particle in chaos_particles {
		for offset in 1 ..< CHAOS_TRAIL_LENGTH {
			trail_index := CHAOS_TRAIL_LENGTH - offset
			particle.trail[trail_index] = particle.trail[trail_index - 1]
		}
		for _ in 0 ..< 4 {
			particle.position = integrate_chaos(particle.position, current_attractor, step)
		}
		if abs(particle.position.x) > 1000 || abs(particle.position.y) > 1000 || abs(particle.position.z) > 1000 {
			init_chaos(current_attractor)
			return
		}
		particle.trail[0] = chaos_world_position(particle.position, current_attractor)
	}
}

draw_chaos :: proc(camera: rl.Camera3D) {
	rl.ClearBackground({247, 246, 241, 255})
	rl.DrawRectangleGradientV(0, 0, WIDTH, HEIGHT, {253, 252, 248, 255}, {235, 234, 228, 255})
	rl.BeginMode3D(camera)
	ink := rl.Color{31, 31, 29, 255}
	accent := rl.Color{142, 89, 58, 255}
	for particle, index in chaos_particles {
		color := ink
		if index % 17 == 0 {
			color = accent
		}
		for trail_index in 0 ..< CHAOS_TRAIL_LENGTH - 1 {
			alpha := (1 - f32(trail_index) / f32(CHAOS_TRAIL_LENGTH)) * 0.32
			rl.DrawLine3D(particle.trail[trail_index], particle.trail[trail_index + 1], fade(color, alpha))
		}
	}
	rl.EndMode3D()

	rl.DrawRectangleGradientV(0, 0, WIDTH, 88, {253, 252, 248, 245}, {253, 252, 248, 0})
	rl.DrawText("ORDER IN CHAOS", 34, 24, 24, {22, 22, 20, 255})
	status := "evolving"
	if chaos_paused {
		status = "paused"
	}
	rl.DrawText(rl.TextFormat("%s  /  deterministic motion  /  %s", attractor_name(current_attractor), status), 34, 53, 14, {86, 84, 78, 255})
	draw_home_button()
	rl.DrawRectangle(0, 674, WIDTH, 46, {250, 249, 245, 240})
	rl.DrawText("drag to orbit", 34, 690, 14, {68, 68, 64, 255})
	rl.DrawText("scroll to zoom", 160, 690, 14, {68, 68, 64, 255})
	rl.DrawText("SPACE pause", 300, 690, 14, {68, 68, 64, 255})
	rl.DrawText("1 Lorenz", 438, 690, 14, {68, 68, 64, 255})
	rl.DrawText("2 Rossler", 530, 690, 14, {68, 68, 64, 255})
	rl.DrawText("3 Aizawa", 630, 690, 14, {68, 68, 64, 255})
	rl.DrawText("R restart", 742, 690, 14, {68, 68, 64, 255})
	rl.DrawText("H home", 1128, 690, 14, {68, 68, 64, 255})
}

draw_boids :: proc(camera: rl.Camera3D, _: f32) {
	rl.ClearBackground({248, 247, 243, 255})
	rl.DrawRectangleGradientV(0, 0, WIDTH, HEIGHT, {255, 255, 253, 255}, {237, 237, 232, 255})
	rl.BeginMode3D(camera)
	rl.DrawCircle3D({}, WORLD_RADIUS, {1, 0, 0}, 90, {28, 28, 28, 20})
	rl.DrawCircle3D({}, WORLD_RADIUS, {0, 0, 1}, 90, {28, 28, 28, 14})
	rl.DrawSphereWires({}, WORLD_RADIUS, 10, 16, {28, 28, 28, 14})
	for index in 0 ..< BOID_COUNT {
		boid := &boids[index]
		color := rl.Color{9, 9, 9, 255}
		if index % 4 == 0 {
			for trail_index in 0 ..< TRAIL_LENGTH - 1 {
				alpha := (1 - f32(trail_index) / f32(TRAIL_LENGTH)) * 0.18
				rl.DrawLine3D(boid.trail[trail_index], boid.trail[trail_index + 1], fade(color, alpha))
			}
		}
		direction := v3_normalize(boid.velocity)
		tail := v3_sub(boid.position, v3_scale(direction, 0.06))
		nose := v3_add(boid.position, v3_scale(direction, 0.18))
		rl.DrawLine3D(tail, nose, fade(color, 0.94))
	}
	rl.EndMode3D()

	rl.DrawRectangleGradientV(0, 0, WIDTH, 88, {255, 255, 253, 245}, {255, 255, 253, 0})
	rl.DrawText("BOIDS: TIME IN FLIGHT", 34, 24, 24, {12, 12, 12, 255})
	status := "in motion"
	if boid_paused {
		status = "paused"
	}
	rl.DrawText(rl.TextFormat("%d agents  /  spatial grid  /  %d fps  /  %s", BOID_COUNT, rl.GetFPS(), status), 34, 53, 14, {76, 76, 76, 255})
	draw_home_button()
	rl.DrawRectangle(0, 674, WIDTH, 46, {252, 252, 249, 238})
	rl.DrawText("drag to orbit", 34, 690, 14, {68, 68, 68, 255})
	rl.DrawText("scroll to zoom", 160, 690, 14, {68, 68, 68, 255})
	rl.DrawText("SPACE pause", 300, 690, 14, {68, 68, 68, 255})
	rl.DrawText("R release a new flock", 431, 690, 14, {68, 68, 68, 255})
	rl.DrawText("H home", 1128, 690, 14, {68, 68, 68, 255})
}

update_life :: proc(dt: f32, paused: ^bool, step_interval, step_timer: ^f32) {
	edit_with_mouse()
	if rl.IsKeyPressed(.SPACE) {
		paused^ = !paused^
	}
	if rl.IsKeyPressed(.R) {
		seed_garden()
		step_timer^ = 0
	}
	if rl.IsKeyPressed(.C) {
		clear_garden()
		paused^ = true
	}
	if rl.IsKeyPressed(.UP) {
		step_interval^ = max(0.04, step_interval^ - 0.02)
	}
	if rl.IsKeyPressed(.DOWN) {
		step_interval^ = min(0.8, step_interval^ + 0.02)
	}
	if rl.IsKeyPressed(.S) {
		evolve()
		step_timer^ = 0
	}
	if !paused^ {
		step_timer^ += dt
		if step_timer^ >= step_interval^ {
			evolve()
			step_timer^ -= step_interval^
		}
	}
}

main :: proc() {
	rl.SetConfigFlags({.MSAA_4X_HINT, .VSYNC_HINT, .WINDOW_RESIZABLE})
	rl.InitWindow(WIDTH, HEIGHT, "Generative Studies")
	defer rl.CloseWindow()
	rl.SetWindowMinSize(WIDTH / 2, HEIGHT / 2)
	rl.SetTargetFPS(60)
	canvas := rl.LoadRenderTexture(WIDTH, HEIGHT)
	defer rl.UnloadRenderTexture(canvas)
	rl.SetTextureFilter(canvas.texture, .BILINEAR)

	seed_garden()
	init_boids()
	init_chaos(.LORENZ)
	screen := Screen.HOME
	life_paused := false
	step_interval: f32 = 0.18
	step_timer: f32
	time: f32

	for !rl.WindowShouldClose() {
		dt := min(rl.GetFrameTime(), 0.05)
		time += dt
		update_canvas_layout()
		mouse := canvas_mouse_position()
		home_requested := rl.IsKeyPressed(.H) || (rl.CheckCollisionPointRec(mouse, home_button()) && rl.IsMouseButtonPressed(.LEFT))
		if screen != .HOME && home_requested {
			screen = .HOME
		}

		switch screen {
		case .HOME:
			rl.SetMouseCursor(.DEFAULT)
			if rl.IsMouseButtonPressed(.LEFT) {
				if rl.CheckCollisionPointRec(mouse, life_card()) {
					screen = .LIFE
				} else if rl.CheckCollisionPointRec(mouse, boids_card()) {
					screen = .BOIDS
				} else if rl.CheckCollisionPointRec(mouse, chaos_card()) {
					screen = .CHAOS
				}
			}
		case .LIFE:
			rl.SetMouseCursor(.CROSSHAIR)
			update_life(dt, &life_paused, &step_interval, &step_timer)
		case .BOIDS:
			rl.SetMouseCursor(.DEFAULT)
			if rl.IsKeyPressed(.SPACE) {
				boid_paused = !boid_paused
			}
			if rl.IsKeyPressed(.R) {
				init_boids()
			}
			if !boid_paused {
				update_boids(dt)
			}
		case .CHAOS:
			rl.SetMouseCursor(.DEFAULT)
			if rl.IsKeyPressed(.SPACE) {
				chaos_paused = !chaos_paused
			}
			if rl.IsKeyPressed(.ONE) {
				init_chaos(.LORENZ)
			} else if rl.IsKeyPressed(.TWO) {
				init_chaos(.ROSSLER)
			} else if rl.IsKeyPressed(.THREE) {
				init_chaos(.AIZAWA)
			} else if rl.IsKeyPressed(.R) {
				init_chaos(current_attractor)
			}
			if !chaos_paused {
				update_chaos()
			}
		}

		rl.BeginTextureMode(canvas)
		switch screen {
		case .HOME:
			draw_home(time)
		case .LIFE:
			draw_background(time)
			draw_garden(time, dt)
			draw_life_header(life_paused)
			draw_home_button()
			draw_life_footer(step_interval)
		case .BOIDS:
			camera := update_orbit_camera(dt)
			draw_boids(camera, time)
		case .CHAOS:
			camera := update_orbit_camera(dt)
			draw_chaos(camera)
		}
		rl.EndTextureMode()

		rl.BeginDrawing()
		rl.ClearBackground({28, 28, 26, 255})
		source := rl.Rectangle{0, 0, WIDTH, -HEIGHT}
		destination := rl.Rectangle{
			canvas_offset.x,
			canvas_offset.y,
			f32(WIDTH) * canvas_scale,
			f32(HEIGHT) * canvas_scale,
		}
		rl.DrawTexturePro(canvas.texture, source, destination, {}, 0, rl.WHITE)
		rl.EndDrawing()
	}
}
