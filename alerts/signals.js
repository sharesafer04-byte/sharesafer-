'use strict';
// Port of the signal logic in lib/main.dart (generateCommand and helpers).

function calculateRSI(prices, period) {
  if (period <= 0 || prices.length < period + 1) return 50.0;
  let avgGain = 0;
  let avgLoss = 0;
  for (let i = 1; i <= period; i++) {
    const change = prices[i] - prices[i - 1];
    if (change > 0) avgGain += change; else avgLoss += -change;
  }
  avgGain /= period;
  avgLoss /= period;
  for (let i = period + 1; i < prices.length; i++) {
    const change = prices[i] - prices[i - 1];
    const gain = change > 0 ? change : 0;
    const loss = change < 0 ? -change : 0;
    avgGain = (avgGain * (period - 1) + gain) / period;
    avgLoss = (avgLoss * (period - 1) + loss) / period;
  }
  if (avgLoss === 0) return avgGain === 0 ? 50.0 : 100.0;
  if (avgGain === 0) return 0.0;
  const rs = avgGain / avgLoss;
  return 100 - 100 / (1 + rs);
}

function calculateEMA(values, period) {
  if (values.length === 0 || period <= 0) return 0;
  if (values.length < period) return values[values.length - 1];
  let ema = values.slice(0, period).reduce((a, b) => a + b, 0) / period;
  const m = 2 / (period + 1);
  for (let i = period; i < values.length; i++) ema = (values[i] - ema) * m + ema;
  return ema;
}

function calculateMACD(closes) {
  if (closes.length < 35) return 0;
  return calculateEMA(closes, 12) - calculateEMA(closes, 26);
}

function calculateMA20(closes) {
  if (closes.length < 20) return closes.length === 0 ? 0 : closes[closes.length - 1];
  let sum = 0;
  for (let i = closes.length - 20; i < closes.length; i++) sum += closes[i];
  return sum / 20;
}

function calculateBacktestScore(closes) {
  if (closes.length < 60) return 0;
  let success = 0;
  let total = 0;
  for (let i = 14; i < closes.length - 3; i++) {
    const rsi = calculateRSI(closes.slice(0, i + 1), 14);
    if (rsi < 30) {
      total++;
      if (closes[i + 3] > closes[i]) success++;
    }
  }
  if (total < 5) return 0;
  return Math.round((success / total) * 100);
}

function detectPattern(candles) {
  if (candles.length < 2) return 'Data kam hai';
  const c = candles[candles.length - 1];
  const prev = candles[candles.length - 2];
  const body = Math.abs(c.close - c.open);
  const range = c.high - c.low;
  if (range === 0) return 'Doji';
  if (body < range * 0.1) return 'Doji';
  const lowerWick = Math.min(c.open, c.close) - c.low;
  const upperWick = c.high - Math.max(c.open, c.close);
  if (lowerWick > body * 2 && upperWick < body * 0.5) return 'Hammer (Bullish)';
  if (upperWick > body * 2 && lowerWick < body * 0.5) return 'Shooting Star (Bearish)';
  if (c.close > c.open && c.close > prev.close) return 'Green Momentum';
  if (c.close < c.open && c.close < prev.close) return 'Red Momentum';
  return 'Normal Candle';
}

// Last trading close per ISO week (same approach as the app).
function weeklyCloses(timestamps, closes) {
  const byKey = new Map();
  for (let i = 0; i < timestamps.length && i < closes.length; i++) {
    if (typeof timestamps[i] !== 'number' || typeof closes[i] !== 'number') continue;
    const d = new Date(timestamps[i] * 1000);
    const weekday = d.getUTCDay() === 0 ? 7 : d.getUTCDay();
    const thursday = new Date(d.getTime() + (4 - weekday) * 86400000);
    const key = `${thursday.getUTCFullYear()}-${thursday.getUTCMonth() + 1}-${thursday.getUTCDate()}`;
    byKey.set(key, closes[i]);
  }
  return [...byKey.values()];
}

// result = Yahoo chart API `chart.result[0]`
function analyze(result) {
  const quote = result.indicators.quote[0];
  const rawPrice = result.meta && result.meta.regularMarketPrice;
  if (typeof rawPrice !== 'number' || rawPrice <= 0) return null;
  const price = rawPrice;

  const closes = quote.close || [];
  const opens = quote.open || [];
  const highs = quote.high || [];
  const lows = quote.low || [];
  const timestamps = result.timestamp || [];
  const valid = closes.filter((x) => typeof x === 'number');

  const weeklyRsi = calculateRSI(weeklyCloses(timestamps, closes), 14);
  const rsi = calculateRSI(valid, 14);
  const ma20 = calculateMA20(valid);
  const ema9 = calculateEMA(valid, 9);
  const ema20 = calculateEMA(valid, 20);
  const ema50 = calculateEMA(valid, 50);
  const macd = calculateMACD(valid);
  const backtestScore = calculateBacktestScore(valid);

  const candles = [];
  const len = closes.length;
  const start = len > 30 ? len - 30 : 0;
  for (let i = start; i < len; i++) {
    if ([closes[i], opens[i], highs[i], lows[i]].every((v) => typeof v === 'number')) {
      candles.push({ open: opens[i], close: closes[i], high: highs[i], low: lows[i] });
    }
  }
  const pattern = detectPattern(candles);

  const enoughData = price > 0 && ma20 > 0 && ema50 > 0 && valid.length >= 50;
  const dailyTrendUp = price > ma20 && ema9 > ema20 && ema20 > ema50;
  const weeklyTrendUp = weeklyRsi >= 50;
  const bullish = (pattern.includes('Hammer') || pattern.includes('Green Momentum')) && price > ema9;
  const bearish = (pattern.includes('Shooting Star') || pattern.includes('Red Momentum')) && price < ema9;

  let command;
  if (!enoughData) command = 'WAIT';
  else if (rsi <= 35 && dailyTrendUp && weeklyTrendUp && macd > 0 && bullish && backtestScore >= 50) command = 'BUY';
  else if ((rsi >= 70 && bearish) || (!dailyTrendUp && price < ma20 && weeklyRsi < 45 && bearish)) command = 'SELL';
  else command = 'HOLD';

  return { command, price, rsi, weeklyRsi, macd, ema9, ema20, ema50, ma20, pattern, backtestScore };
}

module.exports = { analyze, calculateRSI, calculateEMA, calculateMACD, calculateMA20, calculateBacktestScore, detectPattern };
