import os, requests
import feedparser
from google import genai

GEMINI_KEY = os.environ.get("GEMINI_API_KEY")
TG_TOKEN   = os.environ.get("TELEGRAM_TOKEN")
TG_CHAT_ID = os.environ.get("TELEGRAM_CHAT_ID")

client = genai.Client(api_key=GEMINI_KEY)

def get_news():
    url = ("https://news.google.com/rss/search?"
           "q=Nifty+OR+Sensex+OR+RBI+OR+Indian+stock+market"
           "&hl=en-IN&gl=IN&ceid=IN:en")
    feed = feedparser.parse(url)
    arts = feed.entries[:6]
    if not arts:
        return None
    return "\n".join(f"- {a.title} ({a.get('published','')[:10]})" for a in arts)

def analyze(news):
    prompt = f"""You are an Indian stock market analyst. Read these headlines.
Give a SHORT overall bias for today's Indian session (Nifty/BankNifty):
one word - BULLISH, BEARISH, or NEUTRAL. Then 2-3 bullet points in Hinglish
(sentiment + affected stock if any). No extra text.

HEADLINES:
{news}"""
    response = client.models.generate_content(
        model='gemini-2.0-flash',
        contents=prompt
    )
    return response.text

def send_telegram(msg):
    requests.post(
        f"https://api.telegram.org/bot{TG_TOKEN}/sendMessage",
        data={"chat_id": TG_CHAT_ID, "text": msg[:4000]},
        timeout=15)

if __name__ == "__main__":
    news = get_news()
    if not news:
        send_telegram("⚠️ News fetch fail.")
    else:
        result = analyze(news)
        send_telegram("📰 *Morning News AI*\n\n" + result)
        print(result)
