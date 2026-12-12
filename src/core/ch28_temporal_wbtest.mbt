///|
/// R14 regression suite — clause 28 Temporal object model and conversions.
///
/// Every assertion here corresponds to a real test262 family that was
/// failing before the R14 reconstruction: property-bag / string / instance
/// ToTemporalX inputs, `equals` coercion, static `compare`, duration
/// parsing, ISO date arithmetic, intrinsic descriptors, and brand checks.

///|
test "temporal: intrinsic object graph and descriptors" {
  assert_eq(ev("typeof Temporal"), "object")
  assert_eq(ev("typeof Temporal.PlainDate"), "function")
  assert_eq(ev("Temporal.PlainDate.length"), "3")
  assert_eq(ev("Temporal.PlainTime.length"), "0")
  assert_eq(ev("typeof Temporal.PlainDate.prototype.add"), "function")
  assert_eq(ev("Temporal.Duration.compare.length"), "2")
  assert_eq(
    ev(
      "var d=Object.getOwnPropertyDescriptor(Temporal.Duration.prototype,'blank'); typeof d.get+','+String(d.set)+','+String(d.enumerable)+','+String(d.configurable)",
    ),
    "function,undefined,false,true",
  )
  assert_eq(
    ev(
      "Object.getOwnPropertyDescriptor(Temporal.PlainDate.prototype,'constructor').writable",
    ),
    "true",
  )
}

///|
test "temporal: constructors and field getters" {
  assert_eq(
    ev(
      "var d=new Temporal.Duration(5,5,5,5,5,5,5,5,5,0); d.years+','+d.nanoseconds+','+d.sign+','+String(d.blank)",
    ),
    "5,0,1,false",
  )
  assert_eq(ev("new Temporal.Duration().toString()"), "PT0S")
  assert_eq(
    ev("new Temporal.Duration(1,2,3,4,5,6,7,8,9,10).toString()"),
    "P1Y2M3W4DT5H6M7.00800901S",
  )
  assert_eq(
    ev("Temporal.PlainDate.from('2020-05-06').toString()"),
    "2020-05-06",
  )
  assert_eq(ev("Temporal.PlainDate.from('2020-05-06').monthCode"), "M05")
  assert_eq(ev("Temporal.PlainDate.from('2020-05-06').calendarId"), "iso8601")
}

///|
test "temporal: ToTemporalX accepts string, bag and instance" {
  assert_eq(
    ev("Temporal.PlainDate.from({year:2000,month:5,day:2}).toString()"),
    "2000-05-02",
  )
  assert_eq(
    ev(
      "var d=Temporal.PlainDate.from('2000-05-02'); Temporal.PlainDate.from(d).toString()",
    ),
    "2000-05-02",
  )
  assert_eq(ev("Temporal.PlainTime.from('10:30').toString()"), "10:30:00")
  assert_eq(ev("Temporal.Duration.from('PT12H').hours"), "12")
  assert_eq(ev("Temporal.Duration.from({hours:12}).hours"), "12")
}

///|
test "temporal: equals and compare coerce their arguments" {
  assert_eq(ev("new Temporal.PlainDate(2000,5,2).equals('2000-05-02')"), "true")
  assert_eq(
    ev("new Temporal.PlainDate(2000,5,2).equals('2000-05-04')"),
    "false",
  )
  assert_eq(
    ev("Temporal.Duration.compare('PT12H', new Temporal.Duration())"),
    "1",
  )
  assert_eq(ev("Temporal.PlainDate.compare('2000-05-02','2000-05-04')"), "-1")
}

///|
test "temporal: add and subtract perform ISO calendar arithmetic" {
  assert_eq(
    ev("Temporal.PlainDate.from('2000-05-02').add('P3D').toString()"),
    "2000-05-05",
  )
  assert_eq(
    ev("Temporal.PlainDate.from('2000-05-02').add('P1M1W').toString()"),
    "2000-06-09",
  )
  assert_eq(
    ev("Temporal.PlainDate.from('2000-05-02').subtract('P1M1D').toString()"),
    "2000-04-01",
  )
  assert_eq(
    ev("Temporal.PlainDate.from('2020-02-29').add('P1Y').toString()"),
    "2021-02-28",
  )
  assert_eq(
    ev("Temporal.PlainTime.from('10:30').add('PT2H').toString()"),
    "12:30:00",
  )
}

///|
test "temporal: brand checks and valueOf" {
  assert_eq(
    ev(
      "var f=Temporal.Duration.prototype.add; var ok=true; try{f.call({}, new Temporal.Duration())}catch(e){ok=e instanceof TypeError}; String(ok)",
    ),
    "true",
  )
  assert_eq(
    ev(
      "var ok=true; try{Temporal.PlainDate.from('2020-01-01').valueOf()}catch(e){ok=e instanceof TypeError}; String(ok)",
    ),
    "true",
  )
  assert_eq(
    ev(
      "Temporal.PlainDateTime.from('2020-05-06T01:02:03').toPlainDate().toString()",
    ),
    "2020-05-06",
  )
}

///|
test "temporal: duration sign operations and Now namespace" {
  assert_eq(ev("new Temporal.Duration(0,0,0,0,-5).abs().hours"), "5")
  assert_eq(ev("new Temporal.Duration(0,0,0,0,5).negated().hours"), "-5")
  assert_eq(ev("typeof Temporal.Now.plainDateISO"), "function")
  assert_eq(ev("Temporal.Now.timeZoneId()"), "UTC")
}

///|
/// R15 regression suite — clause 28 DifferenceTemporalX / RoundDuration.
/// Every expected value below is taken verbatim from a test262 case that
/// returned a zero Duration before the exact arithmetic layer landed.

///|
fn dv(src : String) -> String {
  ev(
    "var x=" +
    src +
    "; [x.years,x.months,x.weeks,x.days,x.hours,x.minutes,x.seconds,x.milliseconds,x.microseconds,x.nanoseconds].join(',')",
  )
}

///|
test "temporal: since/until produce exact balanced durations" {
  assert_eq(
    dv(
      "new Temporal.PlainDate(1969,10,5).until(new Temporal.PlainDate(1969,7,24),{largestUnit:'days'})",
    ),
    "0,0,0,-73,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(1996,3,3).since(new Temporal.PlainDate(1969,7,24),{largestUnit:'days'})",
    ),
    "0,0,0,9719,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(1997,12,1).until(new Temporal.PlainDate(2001,6,18),{largestUnit:'years'})",
    ),
    "3,6,0,17,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(1997,12,1).since(new Temporal.PlainDate(2001,6,18),{largestUnit:'years'})",
    ),
    "-3,-6,0,-17,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(2000,5,2).until(new Temporal.PlainDate(2001,6,3))",
    ),
    "0,0,0,397,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(2025,8,22).until(new Temporal.PlainDate(2025,8,22))",
    ),
    "0,0,0,0,0,0,0,0,0,0",
  )
}

///|
test "temporal: default largestUnit per Temporal type" {
  assert_eq(
    dv(
      "new Temporal.PlainTime(15,23,30,123,456,789).until(new Temporal.PlainTime(17,0,30,123,456,789))",
    ),
    "0,0,0,0,1,37,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.Instant(1000090061987654321n).since(new Temporal.Instant(1000000000000000000n))",
    ),
    "0,0,0,0,0,0,90061,987,654,321",
  )
  assert_eq(
    dv(
      "new Temporal.ZonedDateTime(1000000000000000000n,'UTC').until(new Temporal.ZonedDateTime(1000090061987654321n,'UTC'))",
    ),
    "0,0,0,0,25,1,1,987,654,321",
  )
}

///|
test "temporal: NudgeToCalendarUnit rounding modes" {
  let base = "new Temporal.PlainDate(2019,1,8).until(new Temporal.PlainDate(2021,9,7),"
  assert_eq(
    dv(base + "{smallestUnit:'years',roundingMode:'halfExpand'})"),
    "3,0,0,0,0,0,0,0,0,0",
  )
  assert_eq(
    dv(base + "{smallestUnit:'months',roundingMode:'halfExpand'})"),
    "0,32,0,0,0,0,0,0,0,0",
  )
  assert_eq(
    dv(base + "{smallestUnit:'weeks',roundingMode:'halfExpand'})"),
    "0,0,139,0,0,0,0,0,0,0",
  )
  assert_eq(
    dv(base + "{smallestUnit:'days',roundingMode:'halfExpand'})"),
    "0,0,0,973,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.PlainDate(2021,9,7).until(new Temporal.PlainDate(2019,1,8),{smallestUnit:'years',roundingMode:'halfExpand'})",
    ),
    "-3,0,0,0,0,0,0,0,0,0",
  )
  assert_eq(
    dv(
      "new Temporal.Instant(217178610123456789n).since(new Temporal.Instant(1572345998271986289n),{smallestUnit:'hours',largestUnit:'hours',roundingMode:'floor'})",
    ),
    "0,0,0,0,-376436,0,0,0,0,0",
  )
}

///|
test "temporal: Duration total and round" {
  assert_eq(ev("new Temporal.Duration(0,0,0,0,1,30).total('minutes')"), "90")
  assert_eq(
    ev("new Temporal.Duration(0,0,0,0,-60).total({unit:'days'})"),
    "-2.5",
  )
  assert_eq(
    ev(
      "new Temporal.Duration(0,0,0,0,0,0,0,999,999999,999999999).total('seconds')",
    ),
    "2.998998999",
  )
  assert_eq(
    dv("new Temporal.Duration(0,0,0,0,1,30).round({smallestUnit:'hours'})"),
    "0,0,0,0,2,0,0,0,0,0",
  )
  assert_eq(
    ev(
      "try{new Temporal.PlainDate(2000,5,2).until(new Temporal.PlainDate(2001,6,3),{largestUnit:'months',smallestUnit:'years'})}catch(e){e.name}",
    ),
    "RangeError",
  )
}
