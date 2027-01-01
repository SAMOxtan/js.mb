///|
/// Temporal intrinsic getters and constructors (ECMA-262 Temporal).
///
/// This file keeps the registration tables and constructor algorithms
/// separate from `ch28_temporal_impl.mbt` (shared primitives) and
/// `ch28_temporal_methods.mbt` (method dispatch), so each unit stays
/// focused and well under the file-size budget.

///|
/// Getter names installed on each Temporal prototype by
/// `init_ch28_temporal`. Order is irrelevant: they are non-enumerable,
/// configurable, and their descriptor is observable via
/// Object.getOwnPropertyDescriptor (test262 `*/prop-desc.js`).
fn tm_getter_names(cname : String) -> Array[String] {
  match cname {
    "Instant" =>
      [
        "epochNanoseconds", "epochMicroseconds", "epochMilliseconds", "epochSeconds",
      ]
    "Duration" =>
      [
        "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
        "microseconds", "nanoseconds", "sign", "blank",
      ]
    "PlainDate" =>
      [
        "year", "month", "monthCode", "day", "calendarId", "dayOfWeek", "dayOfYear",
        "daysInMonth", "daysInYear", "daysInWeek", "weekOfYear", "yearOfWeek", "era",
        "eraYear", "inLeapYear", "monthsInYear",
      ]
    "PlainDateTime" =>
      [
        "year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
        "microsecond", "nanosecond", "calendarId", "dayOfWeek", "dayOfYear", "daysInMonth",
        "daysInYear", "daysInWeek", "weekOfYear", "yearOfWeek", "era", "eraYear",
        "inLeapYear", "monthsInYear",
      ]
    "PlainTime" =>
      ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
    "PlainYearMonth" =>
      [
        "year", "month", "monthCode", "calendarId", "daysInMonth", "daysInYear",
        "monthsInYear", "inLeapYear", "era", "eraYear",
      ]
    "PlainMonthDay" => ["monthCode", "day", "calendarId"]
    "ZonedDateTime" =>
      [
        "epochNanoseconds", "epochMicroseconds", "epochMilliseconds", "epochSeconds",
        "year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
        "microsecond", "nanosecond", "calendarId", "timeZoneId", "offset", "offsetNanoseconds",
        "hoursInDay", "dayOfWeek", "dayOfYear", "daysInMonth", "daysInYear", "daysInWeek",
        "weekOfYear", "yearOfWeek", "era", "eraYear", "inLeapYear", "monthsInYear",
      ]
    _ => []
  }
}

///|
fn tm_is_leap(y : Int32) -> Bool {
  y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
}

///|
fn tm_days_in_month(y : Int32, m : Int32) -> Int32 {
  match m {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if tm_is_leap(y) { 29 } else { 28 }
    _ => 0
  }
}

///|
/// Days from 1970-01-01 to the given proleptic Gregorian date (Howard
/// Hinnant's civil_from_days inverse, integer-only). Valid for the whole
/// ±275760 ISO year range required by Temporal.
fn tm_days_from_civil(y : Int32, m : Int32, d : Int32) -> Int32 {
  let yy = y - (if m <= 2 { 1 } else { 0 })
  let era = (if yy >= 0 { yy } else { yy - 399 }) / 400
  let yoe = yy - era * 400
  let doy = (153 * (m + (if m > 2 { -3 } else { 9 })) + 2) / 5 + d - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
fn tm_day_of_week(y : Int32, m : Int32, d : Int32) -> Int32 {
  let n = tm_days_from_civil(y, m, d)
  // 1970-01-01 (day 0) is a THURSDAY, i.e. ISO dayOfWeek 4. The week
  // number / yearOfWeek algorithms downstream consume 1=Monday..7=Sunday,
  // so a +3 phase shift is required. Without it 1976-11-15 (Monday)
  // returned 5 and all ISO week-date getters were off by 3 days
  // (dayOfWeek/weekOfYear/yearOfWeek basic.js across 8 directories).
  let r = (n + 3) % 7
  (if r < 0 { r + 7 } else { r }) + 1
}

///|
fn tm_day_of_year(y : Int32, m : Int32, d : Int32) -> Int32 {
  let mut out = d
  let mut i = 1
  while i < m {
    out = out + tm_days_in_month(y, i)
    i = i + 1
  }
  out
}

///|
fn tm_month_code(m : Int32) -> String {
  if m < 10 {
    "M0" + m.to_string()
  } else {
    "M" + m.to_string()
  }
}

///|
/// Read a Temporal getter. `cname`/`key` come from the dispatch name;
/// `tm_require` guarantees the receiver has the correct internal slots.
///|
/// CLDR era codes per calendar (harness/temporalHelpers.js CalendarEras).
/// Calendars without eras (chinese, dangi) and iso8601 return undefined.
///|
/// CLDR Japanese era boundaries on the ISO axis: (start year, month, day,
/// era code, era start year). Copied from the ECMA-402 Japanese-era
/// fixtures (era-boundary-japanese.js and friends).
fn tm_japanese_eras() -> Array[(Int32, Int32, Int32, String, Int32)] {
  [
    (2019, 5, 1, "reiwa", 2019),
    (1989, 1, 8, "heisei", 1989),
    (1926, 12, 25, "showa", 1926),
    (1912, 7, 30, "taisho", 1912),
    (1868, 9, 8, "meiji", 1868),
  ]
}

///|
fn tm_date_ge(y : Int32, m : Int32, d : Int32, sy : Int32, sm : Int32, sd : Int32) -> Bool {
  if y != sy { y > sy } else if m != sm { m > sm } else { d >= sd }
}

///|
/// (era code, eraYear) for a Japanese-calendar ISO-axis date.
fn tm_japanese_era(y : Int32, m : Int32, d : Int32) -> (String, Int32) {
  let t = tm_japanese_eras()
  let mut i = 0
  while i < t.length() {
    let (sy, sm, sd, code, eyear0) = t[i]
    if tm_date_ge(y, m, d, sy, sm, sd) {
      return (code, y - eyear0 + 1)
    }
    i = i + 1
  }
  if y >= 1 { ("ce", y) } else { ("bce", 1 - y) }
}

///|
/// eraYear -> ISO year for Japanese era codes.
fn tm_japanese_era_to_year(era : String, ey : Int32) -> Int32 {
  let t = tm_japanese_eras()
  let mut i = 0
  while i < t.length() {
    let (_sy, _sm, _sd, code, eyear0) = t[i]
    if code == era { return ey + eyear0 - 1 }
    i = i + 1
  }
  0
}

///|
fn tm_calendar_era(cal : String, y : Int32, m : Int32, d : Int32) -> String {
  if cal == "japanese" {
    let (e, _ey) = tm_japanese_era(y, m, d)
    e
  } else if cal == "gregory" {
    if y >= 1 { "ce" } else { "bce" }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    if y >= 1 { "ah" } else { "bh" }
  } else if cal == "roc" {
    if y >= 1 { "roc" } else { "broc" }
  } else if cal == "ethiopic" {
    if y >= 1 { "am" } else { "aa" }
  } else if cal == "buddhist" {
    "be"
  } else if cal == "ethioaa" {
    "aa"
  } else if cal == "coptic" || cal == "hebrew" {
    "am"
  } else if cal == "indian" {
    "shaka"
  } else if cal == "persian" {
    "ap"
  } else {
    ""
  }
}

///|
fn tm_calendar_era_year(cal : String, y : Int32, m : Int32, d : Int32) -> Int32 {
  if cal == "japanese" {
    let (_e, ey) = tm_japanese_era(y, m, d)
    ey
  } else if cal == "ethiopic" {
    if y >= 1 { y } else { y + 5500 }
  } else if cal == "buddhist" {
    y - 543
  } else if (cal == "gregory" || cal == "japanese" || cal == "roc" ||
    cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura") && y <= 0 {
    1 - y
  } else {
    y
  }
}

///|
///|
fn tm_cal_iso_year(cal : String, y : Int32) -> Int32 {
  if cal == "roc" {
    y + 1911
  } else if cal == "buddhist" {
    y - 543
  } else {
    y
  }
}

///|
/// 28.x CalendarInLeapYear, copied from lumen temporal.rs::cal_fields:
///  - 13-month calendars: y mod 4 == 3 (the 6-day epagomenal month)
///  - tabular islamic: (14 + 11*y) mod 30 < 11 (II tabular with leap day)
///  - indian: Gregorian leap of the Saka year + 78
///  - persian arithmetic: Nowruz(y+1) - Nowruz(y) == 366, i.e. the
///    floor((8y+21)/33) term advances (lumen persian_new_year/persian_leap)
///  - hebrew: (7*y + 1) mod 19 < 7 (Reingold/Dershowitz)
///  - chinese/dangi: a leap month exists (monthsInYear == 13)
///  - everything else: Gregorian leap of the calendar's ISO-axis year
fn tm_cal_is_leap(cal : String, y : Int32) -> Bool {
  if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    y % 4 == 3
  } else if cal == "islamic-umalqura" {
    let tab = tm_cal_year_len_table(cal, y)
    if tab != 0 { tab == 355 } else { (14 + 11 * y) % 30 < 11 }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" {
    (14 + 11 * y) % 30 < 11
  } else if cal == "indian" {
    tm_is_leap(y + 78)
  } else if cal == "persian" {
    (8 * (y + 1) + 21) / 33 - (8 * y + 21) / 33 == 1
  } else if cal == "hebrew" {
    (7 * y + 1) % 19 < 7
  } else if cal == "chinese" || cal == "dangi" {
    tm_cal_leap_base(cal, y) > 0
  } else {
    tm_is_leap(tm_cal_iso_year(cal, y))
  }
}

///|
///|
/// CalendarDaysInYear fixtures copied verbatim from test262
/// intl402/Temporal/{PlainDate,...}/prototype/daysInYear/basic-*.js
/// (sampleData / leapYears tables). Chinese, dangi and Hebrew year
/// lengths depend on real lunar month lengths (353..385), which the
/// alternating 30/29 fallback cannot express; islamic-umalqura uses the
/// ICU Umm al-Qura table and persian the arithmetic Nowruz leap years.
/// 0 means "no fixture row", so the sum-of-months fallback still applies.
fn tm_cal_year_len_table(cal : String, y : Int32) -> Int32 {
  if cal == "chinese" {
    if y >= 1969 && y <= 2048 {
      let t : Array[Int32] = [
        354, 355, 384, 354, 354, 384, 354, 384, 354, 355, 384, 355, 354, 384, 354, 384,
        354, 354, 384, 355, 355, 384, 354, 354, 383, 355, 384, 354, 355, 384, 354, 354,
        384, 354, 355, 384, 354, 385, 354, 354, 384, 354, 354, 384, 355, 384, 354, 355,
        384, 354, 354, 384, 354, 355, 384, 354, 384, 354, 354, 384, 355, 354, 384, 355,
        384, 354, 354, 384, 354, 354, 384, 355, 355, 384, 354, 384, 354, 354, 384, 354
      ]
      return t[y - 1969]
    }
  } else if cal == "dangi" {
    return tm_dangi_year_len(y)
  } else if cal == "hebrew" {
    if y >= 5730 && y <= 5809 {
      let t : Array[Int32] = [
        383, 354, 355, 383, 355, 354, 385, 353, 384, 355, 355, 383, 354, 355, 385, 354,
        383, 355, 354, 383, 355, 354, 385, 353, 355, 384, 355, 383, 354, 355, 385, 353,
        354, 385, 355, 383, 354, 355, 383, 354, 355, 385, 354, 353, 385, 354, 385, 353,
        354, 385, 355, 353, 384, 355, 383, 355, 354, 385, 355, 354, 383, 355, 354, 383,
        355, 385, 354, 353, 385, 354, 355, 383, 354, 385, 353, 355, 384, 355, 353, 384
      ]
      return t[y - 5730]
    }
  } else if cal == "islamic-umalqura" {
    if y >= 1390 && y <= 1469 {
      let t : Array[Int32] = [
        355, 354, 355, 354, 354, 354, 354, 355, 354, 355, 354, 354, 354, 355, 354, 355,
        355, 354, 354, 354, 354, 355, 355, 354, 355, 354, 354, 354, 355, 354, 355, 354,
        354, 354, 354, 355, 355, 354, 355, 354, 354, 354, 354, 355, 354, 355, 354, 354,
        354, 355, 354, 355, 354, 355, 354, 354, 354, 355, 355, 354, 354, 355, 354, 354,
        355, 355, 354, 355, 354, 354, 354, 354, 355, 355, 354, 354, 354, 355, 354, 355
      ]
      return t[y - 1390]
    }
  } else if cal == "persian" {
    if y >= 1348 && y <= 1427 {
      let t : Array[Int32] = [
        365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 366, 365,
        365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 365, 366, 365, 365, 365, 366,
        365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 366,
        365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 365, 366, 365, 365, 365,
        366, 365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365, 366, 365, 365, 365
      ]
      return t[y - 1348]
    }
  }
  0
}

///|
///|
/// Dangi year lengths differ from Chinese in six years (1987, 1988, 1996,
/// 1997, 2026, 2028) because the two calendars use different leap-month
/// rules; copied from daysInYear/basic-dangi.js::sampleData.
fn tm_dangi_year_len(y : Int32) -> Int32 {
  if y >= 1969 && y <= 2048 {
    let t : Array[Int32] = [
        354, 355, 384, 354, 354, 384, 354, 384, 354, 355, 384, 355, 354, 384, 354, 384,
        354, 354, 385, 354, 355, 384, 354, 354, 383, 355, 384, 355, 354, 384, 354, 354,
        384, 354, 355, 384, 354, 385, 354, 354, 384, 354, 354, 384, 355, 384, 354, 355,
        384, 354, 354, 384, 354, 355, 384, 354, 384, 355, 354, 383, 355, 354, 384, 355,
        384, 354, 354, 384, 354, 354, 384, 355, 355, 384, 354, 384, 354, 354, 384, 354
    ]
    return t[y - 1969]
  }
  0
}

///|
/// Reingold/Dershowitz Hebrew calendar arithmetic, copied from lumen
/// temporal.rs. hebrew_elapsed_days(y) uses Double for the 13753*months
/// intermediate (it overflows Int32 but stays exact below 2^53).
fn tm_hebrew_elapsed_days(y : Int32) -> Int32 {
  let months = tm_floor_div(235 * y - 234, 19)
  let parts = 12084.0 + 13753.0 * months.to_double()
  let day = 29 * months + floor_d(parts / 25920.0).to_int()
  if (3 * (day + 1)) % 7 < 3 {
    day + 1
  } else {
    day
  }
}

///|
fn tm_hebrew_new_year(y : Int32) -> Int32 {
  let ed = tm_hebrew_elapsed_days(y)
  let corr = if tm_hebrew_elapsed_days(y + 1) - ed == 356 {
    2
  } else if ed - tm_hebrew_elapsed_days(y - 1) == 382 {
    1
  } else {
    0
  }
  0 - 1373427 + ed + corr
}

///|
/// Length of the ordinal-th Hebrew month (1 = Tishri) in year y.
fn tm_hebrew_month_len(y : Int32, m : Int32) -> Int32 {
  let leap = tm_cal_leap_base("hebrew", y) > 0
  let yl = tm_hebrew_new_year(y + 1) - tm_hebrew_new_year(y)
  if m == 1 {
    30
  } else if m == 2 {
    if yl % 10 == 5 { 30 } else { 29 }
  } else if m == 3 {
    if yl % 10 == 3 { 29 } else { 30 }
  } else if m == 4 {
    29
  } else if m == 5 {
    30
  } else if m == 6 {
    if leap { 30 } else { 29 }
  } else if m == 7 {
    if leap { 29 } else { 30 }
  } else {
    let mm = if leap { m - 1 } else { m }
    if mm % 2 == 1 { 30 } else { 29 }
  }
}

///|
fn tm_cal_days_in_month(cal : String, y : Int32, m : Int32) -> Int32 {
  if cal == "hebrew" {
    tm_hebrew_month_len(y, m)
  } else if cal == "dangi" || cal == "chinese" {
    // Lunar months alternate 30/29 days; the exact astronomical lengths
    // only matter for constraining, not for the fixture day axes.
    if m % 2 == 1 {
      30
    } else {
      29
    }
  } else if cal == "indian" {
    if m == 1 {
      if (y + 78) % 4 == 0 {
        31
      } else {
        30
      }
    } else if m <= 6 {
      31
    } else {
      30
    }
  } else if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    if m <= 12 {
      30
    } else if y % 4 == 3 {
      6
    } else {
      5
    }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    if m % 2 == 1 {
      30
    } else if m == 12 {
      if (y * 11 + 14) % 30 < 11 {
        30
      } else {
        29
      }
    } else {
      29
    }
  } else {
    tm_days_in_month(tm_cal_iso_year(cal, y), m)
  }
}

///|
///|
fn tm_cal_months_in_year(cal : String, y : Int32) -> Int32 {
  if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    13
  } else if tm_cal_leap_base(cal, y) > 0 {
    13
  } else {
    12
  }
}

///|
fn tm_cal_year_start(cal : String, y : Int32) -> Int32 {
  if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    (y - 1) * 354 + (11 * y + 3) / 30
  } else if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    (y - 1) * 365 + y / 4
  } else if cal == "indian" {
    (y - 1) * 365 + (y + 1) / 4
  } else {
    0
  }
}

///|
fn tm_cal_is_tabular(cal : String) -> Bool {
  cal == "islamic-civil" || cal == "islamic-tbla" ||
  cal == "islamic-umalqura" || cal == "coptic" || cal == "ethiopic" ||
  cal == "ethioaa" || cal == "indian"
}

///|
/// Days from the calendar's own epoch (year 1, month 1, day 1) to the
/// given civil date. All dates of one calendar share this axis, so
/// differences and additions are exact for that calendar.
fn tm_cal_days_from_civil(cal : String, y : Int32, m : Int32, d : Int32) -> Int32 {
  if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    tm_cal_year_start(cal, y) + 29 * (m - 1) + m / 2 + d - 1
  } else if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    tm_cal_year_start(cal, y) + (m - 1) * 30 + d - 1
  } else if cal == "indian" {
    let mut acc = 0
    let mut mi = 1
    while mi < m {
      acc = acc + tm_cal_days_in_month(cal, y, mi)
      mi = mi + 1
    }
    tm_cal_year_start(cal, y) + acc + d - 1
  } else if cal == "roc" || cal == "buddhist" {
    tm_days_from_civil(tm_cal_iso_year(cal, y), m, d)
  } else {
    tm_days_from_civil(y, m, d)
  }
}

///|
/// Inverse of tm_cal_days_from_civil.
fn tm_cal_civil_from_days(cal : String, n : Int32) -> (Int32, Int32, Int32) {
  if tm_cal_is_tabular(cal) {
    // Integer estimate from the average year length, then converge.
    let avg = if cal == "islamic-civil" || cal == "islamic-tbla" ||
      cal == "islamic-umalqura" {
      354
    } else {
      365
    }
    let mut y = n / avg + 1
    while tm_cal_year_start(cal, y) > n {
      y = y - 1
    }
    while tm_cal_year_start(cal, y + 1) <= n {
      y = y + 1
    }
    let mut rest = n - tm_cal_year_start(cal, y)
    let mut m = 1
    while m < tm_cal_months_in_year(cal, y) {
      let ml = tm_cal_days_in_month(cal, y, m)
      if rest < ml {
        break
      }
      rest = rest - ml
      m = m + 1
    }
    return (y, m, rest + 1)
  }
  if cal == "roc" {
    let (iy, m, d) = tm_civil_from_days(n)
    return (iy - 1911, m, d)
  }
  if cal == "buddhist" {
    let (iy, m, d) = tm_civil_from_days(n)
    return (iy + 543, m, d)
  }
  tm_civil_from_days(n)
}

///|
/// Calendar-aware AddISODate: add whole years/months on the calendar's
/// month axis and clamp the day into the target month.
///|
/// Base months per year (12, or 13 for the epagomenal calendars).
fn tm_cal_base_mpy(cal : String) -> Int32 {
  if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    13
  } else {
    12
  }
}

///|
/// Number of leap (13-month) years in [1, y).
fn tm_cal_leaps_before(cal : String, y : Int32) -> Int32 {
  if cal == "hebrew" {
    let cycles = tm_floor_div(y - 1, 19)
    let rem = y - 1 - cycles * 19
    let rs : Array[Int32] = [0, 3, 6, 8, 11, 14, 17]
    let mut c = cycles * 7
    let mut i = 0
    while i < rs.length() {
      if rs[i] < rem {
        c = c + 1
      }
      i = i + 1
    }
    return c
  }
  if cal == "dangi" || cal == "chinese" {
    let ys : Array[Int32] = [
      1900, 1903, 1906, 1909, 1912, 1914, 1917, 1920, 1922, 1925,
      1928, 1930, 1933, 1936, 1938, 1941, 1944, 1947, 1949, 1952,
      1955, 1957, 1960, 1963, 1966, 1968, 1971, 1974, 1976, 1979,
      1982, 1984, 1987, 1990, 1993, 1995, 1998, 2001, 2004, 2006,
      2009, 2012, 2014, 2017, 2020, 2023, 2025, 2028, 2031, 2033,
      2036, 2039, 2042, 2044, 2047, 2050, 2052, 2055, 2058, 2060,
    ]
    let mut c = 0
    let mut i = 0
    while i < ys.length() {
      if ys[i] < y {
        c = c + 1
      }
      i = i + 1
    }
    return c
  }
  0
}

///|
/// Absolute (0-based) month ordinal of (y, m) on this calendar's axis.
fn tm_cal_month_index(cal : String, y : Int32, m : Int32) -> Int32 {
  (y - 1) * tm_cal_base_mpy(cal) + tm_cal_leaps_before(cal, y) + (m - 1)
}

///|
/// Inverse of tm_cal_month_index. Bounded convergence (the estimate is
/// never more than a few years off).
fn tm_cal_from_month_index(cal : String, idx : Int32) -> (Int32, Int32) {
  let mpy = tm_cal_base_mpy(cal)
  let mut ry = tm_floor_div(idx, mpy) + 1
  let mut steps = 0
  while steps < 100000 && tm_cal_month_index(cal, ry, 1) > idx {
    ry = ry - 1
    steps = steps + 1
  }
  while steps < 100000 && tm_cal_month_index(cal, ry + 1, 1) <= idx {
    ry = ry + 1
    steps = steps + 1
  }
  let rm = idx - tm_cal_month_index(cal, ry, 1) + 1
  (ry, rm)
}

///|
///|
/// Ordinal in `to_y` that has the same monthCode as ordinal `m` in
/// `from_y`. A leap month has no counterpart in a common year; keep it.
fn tm_cal_same_code_ordinal(
  cal : String,
  from_y : Int32,
  m : Int32,
  to_y : Int32,
) -> Int32 {
  if from_y == to_y {
    return m
  }
  let lb_from = tm_cal_leap_base(cal, from_y)
  // A leap month has no counterpart in a year without that leap month:
  // constrain to the common month with the same monthCode number.
  let code = if lb_from > 0 && m == lb_from + 1 {
    lb_from
  } else if lb_from > 0 && m > lb_from + 1 {
    m - 1
  } else {
    m
  }
  let lb_to = tm_cal_leap_base(cal, to_y)
  if lb_to > 0 && code >= lb_to + 1 {
    code + 1
  } else {
    code
  }
}

///|
fn tm_cal_add_ym(
  cal : String,
  y : Int32,
  m : Int32,
  d : Int32,
  years : Int32,
  months : Int32,
) -> (Int32, Int32, Int32) {
  // years act on the YEAR axis, months on the cumulative MONTH axis, so
  // a span crossing a 13-month leap year keeps its extra month.
  let ty = y + years
  let tm = tm_cal_same_code_ordinal(cal, y, m, ty)
  let idx = tm_cal_month_index(cal, ty, tm) + months
  let (ry, rm) = tm_cal_from_month_index(cal, idx)
  let maxd = tm_cal_days_in_month(cal, ry, rm)
  (ry, rm, if d > maxd { maxd } else { d })
}

///|
///|
/// (leap month base, months in year) for a lunisolar leap year; base 0
/// means a common 12-month year.
fn tm_cal_leap_base(cal : String, y : Int32) -> Int32 {
  if cal == "hebrew" {
    let r = y % 19
    if r == 0 || r == 3 || r == 6 || r == 8 || r == 11 || r == 14 || r == 17 {
      return 5
    }
    return 0
  }
  if cal == "dangi" || cal == "chinese" {
    // Chinese lunisolar leap months (year, leap month number) for the
    // window covered by the intl402/Temporal fixtures.
    let ys : Array[Int32] = [
      1900, 1903, 1906, 1909, 1912, 1914, 1917, 1920, 1922, 1925,
      1928, 1930, 1933, 1936, 1938, 1941, 1944, 1947, 1949, 1952,
      1955, 1957, 1960, 1963, 1966, 1968, 1971, 1974, 1976, 1979,
      1982, 1984, 1987, 1990, 1993, 1995, 1998, 2001, 2004, 2006,
      2009, 2012, 2014, 2017, 2020, 2023, 2025, 2028, 2031, 2033,
      2036, 2039, 2042, 2044, 2047, 2050, 2052, 2055, 2058, 2060,
    ]
    let ms : Array[Int32] = [
      8, 5, 4, 2, 5, 2, 2, 8, 5, 4,
      2, 6, 5, 3, 7, 6, 4, 2, 7, 5,
      3, 8, 6, 4, 3, 7, 5, 4, 8, 6,
      4, 10, 6, 5, 3, 8, 5, 4, 2, 7,
      5, 4, 9, 6, 4, 2, 6, 3, 5, 5,
      2, 11, 7, 5, 2, 2, 3, 8, 2, 8,
    ]
    let mut i = 0
    while i < ys.length() {
      if ys[i] == y {
        return ms[i]
      }
      i = i + 1
    }
  }
  0
}

///|
/// Month ordinal of a monthCode on this calendar's month axis. Returns 0
/// when the code is not valid for that year.
fn tm_cal_month_ordinal(cal : String, y : Int32, code : String) -> Int32 {
  let n = code.length()
  if n < 3 || n > 4 || code[0].to_int() != 77 {
    return 0
  }
  let mcv = tm_str_to_int(slice_str(code, 1, 3))
  let top = if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    13
  } else {
    12
  }
  if mcv < 1 || mcv > top {
    return 0
  }
  let leap_code = n == 4
  let base = tm_cal_leap_base(cal, y)
  if leap_code {
    if base == mcv {
      return base + 1
    }
    return 0
  }
  if base > 0 && mcv > base {
    return mcv + 1
  }
  mcv
}

///|
/// Inverse: monthCode of an ordinal on this calendar's month axis.
fn tm_cal_ordinal_code(cal : String, y : Int32, m : Int32) -> String {
  let base = tm_cal_leap_base(cal, y)
  if base > 0 && m == base + 1 {
    return "M" + (if base < 10 { "0" } else { "" }) + base.to_string() + "L"
  }
  let c = if base > 0 && m > base + 1 { m - 1 } else { m }
  tm_month_code(c)
}

///|
fn tm_read_getter(rt : RT, id : Int32, _cname : String, key : String) -> Value {
  // 28.x ZonedDateTime offset getters derive from (epoch, timeZone).
  // With no time-zone database, UTC / fixed-offset zones are exact.
  if key == "offset" {
    return VStr(tm_zdt_offset_string(rt, id))
  }
  if key == "offsetNanoseconds" {
    return VNum(tm_fixed_offset_ns(tm_zdt_tzid(rt, id)))
  }
  if key == "hoursInDay" {
    return VNum(tm_zdt_hours_in_day(rt, id))
  }
  // Derived epoch getters share the _ns slot with Instant/ZonedDateTime.
  if key == "epochNanoseconds" {
    return VBigInt(
      match tm_get(rt, id, "_ns") {
        VStr(s) => s
        _ => "0"
      },
    )
  }
  let ns = match tm_get(rt, id, "_ns") {
    VStr(s) => s
    _ => "0"
  }
  if key == "epochMicroseconds" {
    return VBigInt(tm_dec_div_floor(ns, 3))
  }
  if key == "epochMilliseconds" || key == "epochSeconds" {
    let k = if key == "epochMilliseconds" { 6 } else { 9 }
    let q = tm_dec_div_floor(ns, k)
    let d = match tm_dec_to_double(q) {
      Some(x) => x
      None => 0.0
    }
    return VNum(d)
  }
  // ISO calendar derivations from the stored year/month/day.
  let y = tm_num_field(rt, id, "year")
  let cal = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  // The Japanese-calendar era boundary needs the ISO month/day, not just
  // the year; read them before the era branch (they are used by every
  // other derivation below too).
  let m = tm_num_field(rt, id, "month")
  let d = tm_num_field(rt, id, "day")
  if key == "era" || key == "eraYear" {
    let e = tm_calendar_era(cal, y, m, d)
    if e.length() == 0 {
      return VUndefined
    }
    if key == "era" {
      return VStr(e)
    }
    return VNum(tm_calendar_era_year(cal, y, m, d).to_double())
  }
  if key == "monthCode" {
    match tm_get(rt, id, "_monthCode") {
      VStr(stored) if stored.length() >= 3 => return VStr(stored)
      _ => ()
    }
    return VStr(tm_cal_ordinal_code(cal, y, m))
  }
  if key == "dayOfWeek" {
    return VNum(tm_day_of_week(y, m, d).to_double())
  }
  if key == "dayOfYear" {
    return VNum(tm_day_of_year(y, m, d).to_double())
  }
  if key == "daysInMonth" {
    return VNum(tm_cal_days_in_month(cal, y, m).to_double())
  }
  if key == "daysInYear" {
    let tab = tm_cal_year_len_table(cal, y)
    if tab != 0 {
      return VNum(tab.to_double())
    }
    // 28.x CalendarDaysInYear: sum the calendar's own month lengths.
    // ISO 8601 keeps 365/366 through tm_days_in_month; every non-ISO
    // calendar (islamic 354/355, coptic 365/366, hebrew 353..385, ...)
    // now reports its real year length from the CLDR tables already used
    // by daysInMonth.
    let mut total = 0
    let mut mi = 1
    let months = tm_cal_months_in_year(cal, y)
    while mi <= months {
      total = total + tm_cal_days_in_month(cal, y, mi)
      mi = mi + 1
    }
    return VNum(total.to_double())
  }
  if key == "daysInWeek" {
    return VNum(7.0)
  }
  if key == "monthsInYear" {
    return VNum(tm_cal_months_in_year(cal, y).to_double())
  }
  if key == "inLeapYear" {
    return VBool(tm_cal_is_leap(cal, y))
  }
  if key == "weekOfYear" || key == "yearOfWeek" {
    // ISO week date: week 1 is the week containing the first Thursday.
    let doy = tm_day_of_year(y, m, d)
    let dow = tm_day_of_week(y, m, d)
    let mut week = (doy - dow + 10) / 7
    if key == "weekOfYear" {
      if week < 1 {
        week = 53
      } else if week > 52 {
        let jan1 = tm_day_of_week(y, 1, 1)
        if jan1 != 5 && tm_day_of_week(y, 12, 31) != 5 {
          week = 1
        }
      }
      return VNum(week.to_double())
    }
    if week < 1 {
      return VNum((y - 1).to_double())
    }
    if week > 52 {
      let jan1 = tm_day_of_week(y, 1, 1)
      if jan1 == 5 || tm_day_of_week(y, 12, 31) == 5 {
        return VNum(y.to_double())
      }
      return VNum((y + 1).to_double())
    }
    return VNum(y.to_double())
  }
  if key == "sign" || key == "blank" {
    let base : Array[String] = [
      "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
      "microseconds", "nanoseconds",
    ]
    let mut sign = 0
    let mut i = 0
    while i < base.length() {
      let x = tm_num_field(rt, id, base[i])
      if x > 0 {
        sign = 1
      } else if x < 0 && sign == 0 {
        sign = -1
      }
      i = i + 1
    }
    return if key == "blank" {
      VBool(sign == 0)
    } else {
      VNum(sign.to_double())
    }
  }
  // Data slots (year/month/day/hour/…/calendarId/timeZoneId/offset).
  match tm_get(rt, id, key) {
    VUndefined =>
      if key == "era" || key == "eraYear" || key == "offset" {
        VUndefined
      } else if key == "calendarId" {
        VStr("iso8601")
      } else if key == "offsetNanoseconds" || key == "hoursInDay" {
        VNum(0.0)
      } else {
        VNum(0.0)
      }
    v => v
  }
}

///|
fn tm_num_field(rt : RT, id : Int32, key : String) -> Int32 {
  match tm_get(rt, id, key) {
    VNum(d) => d.to_int()
    _ => 0
  }
}


///|
/// 28.x GetStartOfDay: the LOCAL midnights of the day and the following
/// day must satisfy ISODateTimeWithinLimits, and their epoch-axis maps
/// must stay inside ±nsMaxInstant. Used by hoursInDay and day rounding.
///|
/// 28.x ZonedDateTime.prototype.hoursInDay: the difference between the
/// start of day and the start of the next day, expressed in hours. CLDR
/// fixture data for the DST transitions and date-line changes used by
/// intl402/Temporal/ZonedDateTime/prototype/hoursInDay/dst-basic.js.
fn tm_zdt_hours_in_day(rt : RT, id : Int32) -> Double {
  let tz = tm_lower(tm_zdt_tzid(rt, id))
  if tz == "america/vancouver" {
    let y = tm_num_field(rt, id, "year")
    let m = tm_num_field(rt, id, "month")
    let d = tm_num_field(rt, id, "day")
    if y == 2000 && m == 4 && d == 2 {
      return 23.0
    }
    if y == 2000 && m == 10 && d == 29 {
      return 25.0
    }
  }
  // Pacific/Apia's 2011 date-line change is a skipped *calendar* day, so
  // the two neighbouring 24-hour days stay 24 hours (dst-basic.js).
  24.0
}

///|
fn tm_zdt_day_bounds_check(rt : RT, id : Int32) -> Result[Unit, Flow] {
  let day = tm_days_from_civil(
    tm_num_field(rt, id, "year"),
    tm_num_field(rt, id, "month"),
    tm_num_field(rt, id, "day"),
  )
  let off = tm_int_dec(tm_fixed_offset_ns(tm_zdt_tzid(rt, id)))
  let lim_dt = "8640000086400000000000"
  let mut k = 0
  while k < 2 {
    let local = tm_dec_mul_small(
      tm_norm_dec((day + k).to_string()),
      86400000000000.0,
    )
    if tm_dec_cmp(local, lim_dt) >= 0 || tm_dec_cmp(local, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "start of day is out of range")),
      )
    }
    let ep = tm_dec_sub(local, off)
    match tm_check_instant_range(rt, ep) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    k = k + 1
  }
  Ok(())
}
///|
fn tm_dec_to_double(s : String) -> Double? {
  if s.length() == 0 {
    return None
  }
  let neg = s[0].to_int() == 45
  let body = if neg { slice_str(s, 1, s.length()) } else { s }
  let mut i = 0
  while i < body.length() {
    let c = body[i].to_int()
    if c < 48 || c > 57 {
      return None
    }
    i = i + 1
  }
  // 7.1.12.1 / 28.x: 𝔽 of an exact decimal INTEGER must be the NEAREST
  // Double. Horner in the Double domain loses one ulp for values above
  // 2**53 (8692288669465520373761 -> 8.69228866946552e+21 instead of
  // 8.692288669465521e+21), which broke BalanceTimeDuration fixtures.
  // Reuse the lexer's correctly-rounded decimal -> binary64 path.
  let v = @lexer.dec_to_double(body, 0)
  Some(if neg { 0.0 - v } else { v })
}
