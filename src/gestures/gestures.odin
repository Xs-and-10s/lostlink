/*
The gesture recognizer: raw touches in, named gestures out.

	r: Recognizer
	init(&r, DEFAULT_CONFIG)
	feed(&r, touch)        for every finger event (down, move, up, cancel)
	update(&r, now)        once per frame: holds fire on time, not on events
	for e in take_events(&r) { ... }
	preview(&r)            what the fingers look like they're doing, for feedback

A gesture is a finger count (1 to 4 digits) and a motion: tap, hold, swipe,
encircle either way, pinch, spread, rotate either way. Its name is e.g.
TwoDigitEncircleCounter (name()). What a gesture *does* is not decided here:
docs/gestures.md holds the grammar, the game maps names to commands.

One gesture at a time. It starts when the first finger lands. Fingers that
land within the chord window join it; the finger count locks at the first
real movement or when the count-lock time passes, and later fingers are
ignored until every finger has lifted.

Continuous gestures (swipe, pinch, spread, rotate, hold) report Began,
Changed, then Ended, so the camera can follow the fingers. Taps and
encircles are discrete: one Ended event. A swipe whose path turns into a
full loop ends as an encircle: the swipe gets Cancelled, then the encircle
Ended. So a consumer acting live on a two-finger swipe (panning) sees a
cancel when the swipe was really an encircle.

Positions are in points, y down. Nothing here knows about SDL, so tests drive
it with synthetic and recorded touch sequences.
*/
package gestures

import "core:fmt"
import "core:math"
import "core:math/linalg"

MAX_FINGERS :: 10
MAX_DIGITS  :: 4
MAX_PATH    :: 256 // centroid samples kept per gesture (lassos)

Vec2 :: [2]f32

Motion :: enum u8 {
	None,
	Tap,
	Hold,
	Swipe,
	Encircle_Clock,
	Encircle_Counter,
	Pinch,
	Spread,
	Rotate_Clock,
	Rotate_Counter,
}

Gesture :: struct {
	digits: int, // 1 to MAX_DIGITS
	motion: Motion,
}

Phase :: enum u8 {
	Began,
	Changed,
	Ended,
	Cancelled,
}

Event :: struct {
	gesture:     Gesture,
	phase:       Phase,
	pos:         Vec2, // centroid of the fingers now
	start:       Vec2, // centroid when the gesture started
	delta:       Vec2, // centroid movement since the previous event of this gesture
	radius:      f32,  // mean finger distance from the centroid now, points
	scale:       f32,  // finger spread now / at the start (pinch < 1 < spread)
	scale_step:  f32,  // spread change since the previous event, as a factor
	rotation:    f32,  // radians turned since the start; positive is clockwise on screen
	turning:     f32,  // radians the centroid path turned (encircles); positive is clockwise
	duration:    f64,  // seconds since the first finger landed
	deliberate:  bool, // an encircle: a full loop, the only kind allowed to spend charges
	after_hold:  bool, // an encircle that started as a hold (hold, then loop without lifting)
}

Touch_Phase :: enum u8 {
	Down,
	Move,
	Up,
	Cancel,
}

Touch :: struct {
	id:    u64,
	phase: Touch_Phase,
	pos:   Vec2, // points
	time:  f64,  // seconds, any monotonic clock
}

// Timing windows and thresholds. Placeholders until tuned on a device; the
// game overrides them from tuning.json5 (its `gestures` block).
Config :: struct {
	chord_window:      f64, // s: fingers landing this close count as one gesture
	count_lock:        f64, // s: after this, the finger count stops growing
	slop:              f32, // pt: drift that still counts as "not moving"
	tap_max:           f64, // s: longest tap
	hold_min:          f64, // s: shortest hold
	hold_feedback:     f64, // s: when the hold ring starts filling
	swipe_min:         f32, // pt: centroid travel that makes a swipe
	encircle_min:      f32, // degrees of turning that make an encircle
	encircle_path_min: f32, // pt: shortest loop
	encircle_round:    f32, // area enclosed / a circle's area with the same path length (back-and-forth = 0, circle = 1)
	reversal:          f32, // degrees: a sharper turn than this is a reversal and adds no turning
	pinch_min:         f32, // fraction the spread must change by (0.25 = 25%)
	pinch_live:        f32, // fraction at which a live pinch begins, if nothing else has
	rotate_min:        f32, // degrees
	rotate_scale_tol:  f32, // fraction the spread may change during a rotate
	sample_step:       f32, // pt between samples of the centroid path
}

DEFAULT_CONFIG :: Config {
	chord_window      = 0.08,
	count_lock        = 0.15,
	slop              = 10,
	tap_max           = 0.25,
	hold_min          = 0.40,
	hold_feedback     = 0.15,
	swipe_min         = 24,
	encircle_min      = 300,
	encircle_path_min = 120,
	encircle_round    = 0.3,
	reversal          = 150,
	pinch_min         = 0.25,
	pinch_live        = 0.08,
	rotate_min        = 30,
	rotate_scale_tol  = 0.15,
	sample_step       = 4,
}

Finger :: struct {
	id:       u64,
	pos:      Vec2,
	start:    Vec2,
	down:     bool, // still touching
	angle:    f32,  // unwrapped angle around the centroid, radians
	last_dir: f32,  // the last raw angle, for unwrapping
}

State :: enum u8 {
	Idle,    // no fingers
	Forming, // fingers landing; count not locked yet
	Active,  // count locked; motion may or may not be known yet
	Ending,  // some fingers lifted; waiting for the rest (ignored for new gestures)
	Spent,   // cancelled or rejected; wait for every finger to lift
}

Recognizer :: struct {
	config:    Config,
	state:     State,
	fingers:   [MAX_FINGERS]Finger,
	n:         int, // fingers in the gesture
	ignored:   [MAX_FINGERS]u64, // fingers that landed after the count locked
	n_ignored: int,
	digits:    int,

	t0:          f64, // first finger down
	now:         f64,
	start_c:     Vec2, // centroid when the count locked
	last_c:      Vec2, // centroid at the previous event
	start_r:     f32,  // mean finger distance from the centroid at lock
	last_scale:  f32,
	last_rot:    f32,
	moved:       bool, // some finger passed the slop

	// Centroid path, for encircles.
	last_sample: Vec2,
	last_seg:    Vec2,
	has_seg:     bool,
	turning:     f32, // radians, signed
	path_len:    f32,
	path:        [MAX_PATH]Vec2, // the centroid's path, for lassos
	path_n:      int,

	motion: Motion, // the continuous motion in progress, if any
	after_hold: bool,
	events: [dynamic]Event,
}

init :: proc(r: ^Recognizer, config := DEFAULT_CONFIG) {
	r^ = {config = config}
}

destroy :: proc(r: ^Recognizer) {
	delete(r.events)
}

name :: proc(g: Gesture, allocator := context.temp_allocator) -> string {
	DIGITS := [MAX_DIGITS + 1]string{"Zero", "One", "Two", "Three", "Four"}
	MOTIONS := [Motion]string{
		.None = "None", .Tap = "Tap", .Hold = "Hold", .Swipe = "Swipe",
		.Encircle_Clock = "EncircleClock", .Encircle_Counter = "EncircleCounter",
		.Pinch = "Pinch", .Spread = "Spread",
		.Rotate_Clock = "RotateClock", .Rotate_Counter = "RotateCounter",
	}
	return fmt.aprintf("%sDigit%s", DIGITS[clamp(g.digits, 0, MAX_DIGITS)], MOTIONS[g.motion], allocator = allocator)
}

// The events since the last call. Valid until the next feed or update.
take_events :: proc(r: ^Recognizer) -> []Event {
	out := make([]Event, len(r.events), context.temp_allocator)
	copy(out, r.events[:])
	clear(&r.events)
	return out
}

// ---------------------------------------------------------------------------

feed :: proc(r: ^Recognizer, t: Touch) {
	r.now = max(r.now, t.time)
	switch t.phase {
	case .Down:   finger_down(r, t)
	case .Move:   finger_move(r, t)
	case .Up:     finger_up(r, t, false)
	case .Cancel: finger_up(r, t, true)
	}
}

// Call every frame: holds and count locks happen with no touch events.
update :: proc(r: ^Recognizer, now: f64) {
	r.now = max(r.now, now)
	if r.state == .Forming && r.now - r.t0 >= r.config.count_lock do lock(r)
	if r.state == .Active {
		track(r)
		classify(r)
	}
}

finger_down :: proc(r: ^Recognizer, t: Touch) {
	switch r.state {
	case .Idle:
		r.fingers = {}
		r.n = 0
		r.n_ignored = 0
		r.t0 = t.time
		r.motion = .None
		r.moved = false
		r.has_seg = false
		r.turning = 0
		r.path_len = 0
		r.path_n = 0
		r.state = .Forming
		add_finger(r, t)
	case .Forming:
		if t.time - r.t0 <= r.config.chord_window || !r.moved {
			add_finger(r, t)
			if r.n >= MAX_DIGITS do lock(r)
		} else {
			ignore(r, t.id)
		}
	case .Active, .Ending, .Spent:
		ignore(r, t.id)
	}
}

add_finger :: proc(r: ^Recognizer, t: Touch) {
	if r.n >= MAX_DIGITS {
		ignore(r, t.id)
		return
	}
	r.fingers[r.n] = {id = t.id, pos = t.pos, start = t.pos, down = true}
	r.n += 1
}

ignore :: proc(r: ^Recognizer, id: u64) {
	if r.n_ignored < MAX_FINGERS {
		r.ignored[r.n_ignored] = id
		r.n_ignored += 1
	}
}

is_ignored :: proc(r: ^Recognizer, id: u64) -> bool {
	for i in 0 ..< r.n_ignored do if r.ignored[i] == id do return true
	return false
}

find :: proc(r: ^Recognizer, id: u64) -> ^Finger {
	for i in 0 ..< r.n do if r.fingers[i].id == id do return &r.fingers[i]
	return nil
}

finger_move :: proc(r: ^Recognizer, t: Touch) {
	f := find(r, t.id)
	if f == nil || !f.down do return
	f.pos = t.pos
	if linalg.length(f.pos - f.start) > r.config.slop {
		r.moved = true
		if r.state == .Forming do lock(r)
	}
	// Tracking and classifying wait for update(): SDL delivers fingers one
	// event at a time, and between two fingers' moves the hand looks like it
	// pinched or turned for an instant.
}

finger_up :: proc(r: ^Recognizer, t: Touch, cancelled: bool) {
	f := find(r, t.id)
	if f == nil do return // an ignored finger, or one from before a reset
	f.pos = t.pos
	f.down = false
	if cancelled {
		// The system took the touch (an incoming call, a system gesture).
		if r.state == .Active || r.state == .Ending do cancel(r)
		r.state = .Spent
	}
	switch r.state {
	case .Idle:
	case .Forming:
		lock(r)
		if r.state == .Active do r.state = .Ending
	case .Active:
		track(r)
		classify(r)
		if r.state == .Active do r.state = .Ending
	case .Ending, .Spent:
	}
	if all_up(r) {
		if r.state == .Ending do finish(r)
		reset(r)
	}
}

all_up :: proc(r: ^Recognizer) -> bool {
	for i in 0 ..< r.n do if r.fingers[i].down do return false
	return true
}

reset :: proc(r: ^Recognizer) {
	r.state = .Idle
	r.n = 0
	r.n_ignored = 0
	r.motion = .None
}

// The finger count is settled: start measuring from here.
lock :: proc(r: ^Recognizer) {
	if r.state != .Forming do return
	r.digits = r.n
	r.state = .Active
	// Measure from where the fingers landed, so the movement that locked
	// the count counts toward the gesture.
	c := start_centroid(r)
	r.start_c = c
	r.last_c = c
	r.last_sample = c
	r.path[0] = c
	r.path_n = 1
	sum: f32
	for i in 0 ..< r.n do sum += linalg.length(r.fingers[i].start - c)
	r.start_r = sum / f32(max(r.n, 1))
	r.last_scale = 1
	r.last_rot = 0
	for i in 0 ..< r.n {
		f := &r.fingers[i]
		d := f.start - c
		f.last_dir = math.atan2(d.y, d.x)
		f.angle = 0
	}
}

start_centroid :: proc(r: ^Recognizer) -> Vec2 {
	sum: Vec2
	for i in 0 ..< r.n do sum += r.fingers[i].start
	return sum / f32(max(r.n, 1))
}

centroid :: proc(r: ^Recognizer) -> Vec2 {
	sum: Vec2
	for i in 0 ..< r.n do sum += r.fingers[i].pos
	return sum / f32(max(r.n, 1))
}

spread :: proc(r: ^Recognizer, c: Vec2) -> f32 {
	sum: f32
	for i in 0 ..< r.n do sum += linalg.length(r.fingers[i].pos - c)
	return sum / f32(max(r.n, 1))
}

scale_now :: proc(r: ^Recognizer) -> f32 {
	if r.n < 2 || r.start_r < 1 do return 1
	return spread(r, centroid(r)) / r.start_r
}

rotation_now :: proc(r: ^Recognizer) -> f32 {
	if r.n < 2 do return 0
	sum: f32
	for i in 0 ..< r.n do sum += r.fingers[i].angle
	return sum / f32(r.n)
}

// Follow each finger's angle around the centroid, and sample the centroid's
// path for encircles.
track :: proc(r: ^Recognizer) {
	c := centroid(r)
	if r.n >= 2 {
		for i in 0 ..< r.n {
			f := &r.fingers[i]
			d := f.pos - c
			if linalg.length(d) < 1 do continue
			a := math.atan2(d.y, d.x)
			step := a - f.last_dir
			for step > math.PI do step -= math.TAU
			for step < -math.PI do step += math.TAU
			f.angle += step
			f.last_dir = a
		}
	}
	seg := c - r.last_sample
	l := linalg.length(seg)
	if l >= r.config.sample_step {
		if r.has_seg {
			// y is down, so a positive cross product turns clockwise on screen.
			cross := r.last_seg.x * seg.y - r.last_seg.y * seg.x
			dot := linalg.dot(r.last_seg, seg)
			step := math.atan2(cross, dot)
			// Doubling back (a pan left then right) is a reversal, not a
			// turn: its sign is noise, so it mustn't count toward a loop.
			if abs(step) < math.to_radians(r.config.reversal) do r.turning += step
		}
		r.last_seg = seg
		r.has_seg = true
		r.last_sample = c
		r.path_len += l
		if r.path_n < MAX_PATH {
			r.path[r.path_n] = c
			r.path_n += 1
		} else {
			// Long path: keep every other sample and carry on.
			for i in 0 ..< MAX_PATH / 2 do r.path[i] = r.path[i * 2]
			r.path[MAX_PATH / 2] = c
			r.path_n = MAX_PATH / 2 + 1
		}
	}
}

// Decide what the fingers are doing, and report continuous gestures as they
// go. Called on every move, every frame while active, and on lift.
classify :: proc(r: ^Recognizer) {
	cfg := &r.config
	c := centroid(r)
	travel := linalg.length(c - r.start_c)
	scale := scale_now(r)
	rot := rotation_now(r)
	held := r.now - r.t0

	// How far the fingers went in each way of moving, in points: toward or
	// away from each other (dr), around each other (arc), all together
	// (travel). The biggest one wins.
	dr := abs(scale - 1) * r.start_r
	arc := abs(rot) * r.start_r

	switch r.motion {
	case .None:
		// Two fingers pinch live (zoom) from a small change. Three or more
		// pinch only to fuse, so they need a full pinch_min: a three-finger
		// twist always wobbles the spread a little, and that used to win.
		pinch_at := r.n >= 3 ? cfg.pinch_min : cfg.pinch_live
		if r.n >= 2 && abs(scale - 1) >= pinch_at && dr >= arc && dr >= travel * 0.7 {
			begin(r, scale < 1 ? .Pinch : .Spread)
		} else if r.n >= 2 && abs(rot) >= math.to_radians(cfg.rotate_min) && abs(scale - 1) <= (r.n >= 3 ? cfg.pinch_min : cfg.rotate_scale_tol) && arc >= travel * 0.7 {
			begin(r, rot > 0 ? .Rotate_Clock : .Rotate_Counter)
		} else if travel >= cfg.swipe_min && travel > dr && travel > arc {
			begin(r, .Swipe)
		} else if !r.moved && held >= cfg.hold_min && any_down(r) {
			begin(r, .Hold)
		}
	case .Pinch, .Spread:
		// Live: zoom follows the fingers both ways; the name is fixed by
		// where it ends up.
		change(r)
	case .Rotate_Clock, .Rotate_Counter, .Swipe, .Hold:
		change(r)
	case .Tap, .Encircle_Clock, .Encircle_Counter:
	}
}

any_down :: proc(r: ^Recognizer) -> bool {
	for i in 0 ..< r.n do if r.fingers[i].down do return true
	return false
}

begin :: proc(r: ^Recognizer, m: Motion) {
	r.motion = m
	emit(r, m, .Began)
}

change :: proc(r: ^Recognizer) {
	c := centroid(r)
	if c == r.last_c && scale_now(r) == r.last_scale && rotation_now(r) == r.last_rot do return
	emit(r, r.motion, .Changed)
}

// Every finger is up: name the finished gesture.
finish :: proc(r: ^Recognizer) {
	cfg := &r.config
	held := r.now - r.t0
	loop := is_loop(r)
	switch r.motion {
	case .None:
		if loop {
			emit(r, r.turning > 0 ? .Encircle_Clock : .Encircle_Counter, .Ended)
		} else if !r.moved && held <= cfg.tap_max {
			emit(r, .Tap, .Ended)
		}
		// Otherwise: too long for a tap, too short for a hold, or a wobble.
		// Nothing.
	case .Swipe:
		if loop {
			emit(r, .Swipe, .Cancelled)
			emit(r, r.turning > 0 ? .Encircle_Clock : .Encircle_Counter, .Ended)
		} else {
			emit(r, .Swipe, .Ended)
		}
	case .Pinch, .Spread:
		// A live pinch that never got far is only a zoom: it ends Cancelled,
		// so nothing discrete (a fuse) fires on it.
		scale := scale_now(r)
		m: Motion = scale < 1 ? .Pinch : .Spread
		if abs(scale - 1) < cfg.pinch_min {
			emit(r, r.motion, .Cancelled)
		} else {
			if m != r.motion {
				// It began one way and ended the other: report what it ended as.
				emit(r, r.motion, .Cancelled)
				r.motion = m
				emit(r, m, .Began)
			}
			emit(r, m, .Ended)
		}
	case .Hold:
		if loop {
			// Hold, then loop without lifting: a two-step deliberate gesture.
			emit(r, .Hold, .Cancelled)
			r.after_hold = true
			emit(r, r.turning > 0 ? .Encircle_Clock : .Encircle_Counter, .Ended)
			r.after_hold = false
		} else {
			emit(r, .Hold, .Ended)
		}
	case .Rotate_Clock, .Rotate_Counter:
		emit(r, r.motion, .Ended)
	case .Tap, .Encircle_Clock, .Encircle_Counter:
	}
}

// A loop turns far enough, is long enough, and encloses real area: a
// back-and-forth stroke turns but encloses nothing.
is_loop :: proc(r: ^Recognizer) -> bool {
	cfg := &r.config
	if abs(math.to_degrees(r.turning)) < cfg.encircle_min || r.path_len < cfg.encircle_path_min do return false
	circle := r.path_len * r.path_len / (4 * math.PI)
	return abs(path_area(r.path[:r.path_n])) >= cfg.encircle_round * circle
}

// Signed area of the closed path (shoelace).
path_area :: proc(p: []Vec2) -> f32 {
	a: f32
	n := len(p)
	for i in 0 ..< n {
		q := p[(i + 1) % n]
		a += p[i].x * q.y - q.x * p[i].y
	}
	return a / 2
}

cancel :: proc(r: ^Recognizer) {
	if r.motion != .None do emit(r, r.motion, .Cancelled)
	r.motion = .None
}

emit :: proc(r: ^Recognizer, m: Motion, phase: Phase) {
	c := centroid(r)
	s := scale_now(r)
	e := Event{
		gesture    = {r.digits, m},
		phase      = phase,
		pos        = c,
		start      = r.start_c,
		delta      = c - r.last_c,
		radius     = r.n >= 2 ? spread(r, c) : 0,
		scale      = s,
		scale_step = r.last_scale > 0 ? s / r.last_scale : 1,
		rotation   = rotation_now(r),
		turning    = r.turning,
		duration   = r.now - r.t0,
		deliberate = m == .Encircle_Clock || m == .Encircle_Counter,
		after_hold = r.after_hold,
	}
	r.last_c = c
	r.last_scale = s
	r.last_rot = e.rotation
	append(&r.events, e)
}

// ---------------------------------------------------------------------------
// Early feedback, for the overlay and HUD while fingers are still down.

Preview :: struct {
	active:   bool,
	digits:   int,    // fingers so far (locked or not)
	locked:   bool,
	motion:   Motion, // the continuous motion in progress, or the likeliest discrete one
	progress: f32,    // 0..1 toward recognition: hold time, encircle loop
	pos:      Vec2,
	start:    Vec2,
	fingers:  [MAX_DIGITS]Vec2,
	n:        int,
	turning:  f32,
}

preview :: proc(r: ^Recognizer) -> Preview {
	p: Preview
	if r.state == .Idle || r.state == .Spent do return p
	cfg := &r.config
	p.active = true
	p.digits = r.n
	p.locked = r.state != .Forming
	p.pos = centroid(r)
	p.start = r.start_c
	p.n = r.n
	p.turning = r.turning
	for i in 0 ..< r.n do p.fingers[i] = r.fingers[i].pos
	p.motion = r.motion
	held := r.now - r.t0
	loop := abs(math.to_degrees(r.turning)) / cfg.encircle_min
	switch {
	case r.motion == .Hold:
		p.progress = 1
	case r.motion == .None && !r.moved:
		// Could become a hold: fill the ring after the feedback delay.
		p.progress = f32(clamp((held - cfg.hold_feedback) / (cfg.hold_min - cfg.hold_feedback), 0, 1))
		if held > cfg.hold_feedback do p.motion = .Hold
	case (r.motion == .None || r.motion == .Swipe) && loop > 0.25:
		p.motion = r.turning > 0 ? .Encircle_Clock : .Encircle_Counter
		p.progress = min(loop, 1)
	case:
		p.progress = 1
	}
	return p
}

// The centroid's path for the current or just-finished gesture (points).
// Valid until the next gesture starts.
path :: proc(r: ^Recognizer) -> []Vec2 {
	return r.path[:r.path_n]
}

// Is p inside the closed polygon `poly` (even-odd rule)?
inside :: proc(poly: []Vec2, p: Vec2) -> bool {
	n := len(poly)
	if n < 3 do return false
	in_ := false
	j := n - 1
	for i in 0 ..< n {
		a, b := poly[i], poly[j]
		if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
			in_ = !in_
		}
		j = i
	}
	return in_
}
