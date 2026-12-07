
#include <Trade/Trade.mqh>
CTrade trade;

input double RiskPercent = 0.25;
input double DailyLossLimit = 1.0;
input int FastEMA = 50;
input int SlowEMA = 200;
input int RSIPeriod = 14;
input int ATRPeriod = 14;
input double ATRMultiplier = 1.5;
input double RewardRisk = 2.0;
input ulong MagicNumber = 979797;

int fastHandle, slowHandle, rsiHandle, atrHandle;
datetime lastBar = 0;
double dayStartEquity = 0;
int currentDay = -1;

int OnInit()
{
   fastHandle = iMA(_Symbol, PERIOD_M30, FastEMA, 0, MODE_EMA, PRICE_CLOSE);
   slowHandle = iMA(_Symbol, PERIOD_M30, SlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   rsiHandle = iRSI(_Symbol, PERIOD_M30, RSIPeriod, PRICE_CLOSE);
   atrHandle = iATR(_Symbol, PERIOD_M30, ATRPeriod);

   if(fastHandle == INVALID_HANDLE ||
      slowHandle == INVALID_HANDLE ||
      rsiHandle == INVALID_HANDLE ||
      atrHandle == INVALID_HANDLE)
      return INIT_FAILED;

   trade.SetExpertMagicNumber(MagicNumber);
   Print("My GOLD Bot initialized - DEMO TEST ONLY");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(fastHandle);
   IndicatorRelease(slowHandle);
   IndicatorRelease(rsiHandle);
   IndicatorRelease(atrHandle);
}

void OnTick()
{
   MqlDateTime tm;
   TimeToStruct(TimeCurrent(), tm);

   if(currentDay != tm.day_of_year)
   {
      currentDay = tm.day_of_year;
      dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   }

   if(dayStartEquity <= 0) return;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity <= dayStartEquity * (1.0 - DailyLossLimit / 100.0))
   {
      Comment("Daily loss limit reached. Trading stopped.");
      return;
   }

   datetime bar = iTime(_Symbol, PERIOD_M30, 0);
   if(bar == lastBar || bar == 0) return;
   lastBar = bar;

   if(PositionSelect(_Symbol)) return;

   double fast[], slow[], rsi[], atr[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);

   if(CopyBuffer(fastHandle, 0, 0, 3, fast) < 3) return;
   if(CopyBuffer(slowHandle, 0, 0, 3, slow) < 3) return;
   if(CopyBuffer(rsiHandle, 0, 0, 3, rsi) < 3) return;
   if(CopyBuffer(atrHandle, 0, 0, 3, atr) < 3) return;

   bool buySignal = fast[1] > slow[1] && rsi[2] <= 50 && rsi[1] > 50;
   bool sellSignal = fast[1] < slow[1] && rsi[2] >= 50 && rsi[1] < 50;

   if(!buySignal && !sellSignal) return;

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double entry = buySignal ? ask : bid;
   double slDistance = atr[1] * ATRMultiplier;

   if(slDistance <= 0) return;

   double sl = buySignal ? entry - slDistance : entry + slDistance;
   double tp = buySignal ? entry + slDistance * RewardRisk
                         : entry - slDistance * RewardRisk;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(tickSize <= 0 || tickValue <= 0 || step <= 0) return;

   double riskMoney = equity * RiskPercent / 100.0;
   double lossPerLot = (slDistance / tickSize) * tickValue;
   if(lossPerLot <= 0) return;

   double lots = riskMoney / lossPerLot;
   lots = MathFloor(lots / step) * step;

   if(lots < minLot)
   {
      Print("Trade skipped: minimum lot exceeds risk limit.");
      return;
   }

   lots = MathMin(lots, maxLot);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_VOLUME_DIGITS);
   lots = NormalizeDouble(lots, digits);

   if(buySignal)
      trade.Buy(lots, _Symbol, 0, sl, tp, "My GOLD Bot BUY");

   if(sellSignal)
      trade.Sell(lots, _Symbol, 0, sl, tp, "My GOLD Bot SELL");
}
