//+------------------------------------------------------------------+
//| DerivForexAutoTrader.mq5                                         |
//| Demo-only EMA crossover + RSI + ATR risk controls                |
//| Prototype v0.1                                                   |
//+------------------------------------------------------------------+
#property strict
#property version "0.10"
#property description "Demo-only Deriv Forex EA. Test thoroughly."

#include <Trade/Trade.mqh>

input group "Signal settings"
input ENUM_TIMEFRAMES InpSignalTimeframe = PERIOD_M15;
input int InpFastEMA = 20;
input int InpSlowEMA = 50;
input int InpRSIPeriod = 14;
input double InpBuyRSIMin = 50.0;
input double InpSellRSIMax = 50.0;
input int InpATRPeriod = 14;

input group "Risk controls"
input double InpRiskPercent = 0.25;
input double InpRewardRisk = 1.5;
input double InpMaxDailyLossPercent = 2.0;
input int InpMaxSpreadPoints = 30;
input ulong InpMagicNumber = 6120601;
input int InpSlippagePoints = 20;

input group "Execution"
input bool InpAllowNewTrades = true;

CTrade trade;
int fastHandle = INVALID_HANDLE;
int slowHandle = INVALID_HANDLE;
int rsiHandle = INVALID_HANDLE;
int atrHandle = INVALID_HANDLE;
datetime lastBarTime = 0;
int trackedDay = -1;
double dayStartEquity = 0.0;
bool dailyLockout = false;

//+------------------------------------------------------------------+
int OnInit()
{
   // Hard safety gate: this prototype must not trade a real account.
   ENUM_ACCOUNT_TRADE_MODE mode =
      (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(mode != ACCOUNT_TRADE_MODE_DEMO)
   {
      Print("SAFETY BLOCK: v0.1 only runs on DEMO accounts.");
      return INIT_FAILED;
   }

   if(InpFastEMA <= 0 || InpSlowEMA <= InpFastEMA ||
      InpRSIPeriod <= 0 || InpATRPeriod <= 0 ||
      InpRiskPercent <= 0.0 || InpRiskPercent > 1.0 ||
      InpRewardRisk <= 0.0 || InpMaxDailyLossPercent <= 0.0 ||
      InpMaxSpreadPoints <= 0)
   {
      Print("Invalid inputs. Check strategy and risk settings.");
      return INIT_PARAMETERS_INCORRECT;
   }

   fastHandle = iMA(_Symbol, InpSignalTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   slowHandle = iMA(_Symbol, InpSignalTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   rsiHandle = iRSI(_Symbol, InpSignalTimeframe, InpRSIPeriod, PRICE_CLOSE);
   atrHandle = iATR(_Symbol, InpSignalTimeframe, InpATRPeriod);

   if(fastHandle == INVALID_HANDLE || slowHandle == INVALID_HANDLE ||
      rsiHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles. Error: ", GetLastError());
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippagePoints);
   trade.SetTypeFillingBySymbol(_Symbol);
   ResetDailyBaseline();

   Print("Initialized on DEMO: ", _Symbol, " / ", EnumToString(InpSignalTimeframe));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(fastHandle != INVALID_HANDLE) IndicatorRelease(fastHandle);
   if(slowHandle != INVALID_HANDLE) IndicatorRelease(slowHandle);
   if(rsiHandle != INVALID_HANDLE) IndicatorRelease(rsiHandle);
   if(atrHandle != INVALID_HANDLE) IndicatorRelease(atrHandle);
}

//+------------------------------------------------------------------+
void OnTick()
{
   // Re-check account mode on every tick.
   ENUM_ACCOUNT_TRADE_MODE mode =
      (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(mode != ACCOUNT_TRADE_MODE_DEMO)
      return;

   UpdateDailyRiskState();
   if(dailyLockout || !InpAllowNewTrades)
      return;
   if(!IsNewBar() || !SpreadIsAcceptable())
      return;
   if(HasOpenPositionForThisEA())
      return;

   EvaluateAndTrade();
}

//+------------------------------------------------------------------+
void ResetDailyBaseline()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   trackedDay = dt.day_of_year;
   dayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   dailyLockout = false;
}

//+------------------------------------------------------------------+
void UpdateDailyRiskState()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.day_of_year != trackedDay)
      ResetDailyBaseline();

   if(dayStartEquity <= 0.0)
      return;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double lossPct = 100.0 * (dayStartEquity - equity) / dayStartEquity;
   if(lossPct >= InpMaxDailyLossPercent)
   {
      dailyLockout = true;
      Print("DAILY LOSS LOCKOUT: ", DoubleToString(lossPct, 2),
            "%. New trades disabled until next server day.");
   }
}

//+------------------------------------------------------------------+
bool IsNewBar()
{
   datetime current = iTime(_Symbol, InpSignalTimeframe, 0);
   if(current <= 0 || current == lastBarTime)
      return false;
   lastBarTime = current;
   return true;
}

//+------------------------------------------------------------------+
bool SpreadIsAcceptable()
{
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return false;
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return false;
   double spreadPoints = (tick.ask - tick.bid) / point;
   if(spreadPoints > InpMaxSpreadPoints)
   {
      Print("Spread filter: ", DoubleToString(spreadPoints, 1),
            " points; max ", InpMaxSpreadPoints);
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
bool HasOpenPositionForThisEA()
{
   for(int i = PositionsTotal() - 1; i >= 0; --i)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
bool ReadBufferValue(const int handle, const int shift, double &value)
{
   double data[];
   ArraySetAsSeries(data, true);
   if(CopyBuffer(handle, 0, shift, 1, data) != 1)
      return false;
   value = data[0];
   return MathIsValidNumber(value);
}

//+------------------------------------------------------------------+
void EvaluateAndTrade()
{
   double fast1, fast2, slow1, slow2, rsi1, atr1;
   if(!ReadBufferValue(fastHandle, 1, fast1) ||
      !ReadBufferValue(fastHandle, 2, fast2) ||
      !ReadBufferValue(slowHandle, 1, slow1) ||
      !ReadBufferValue(slowHandle, 2, slow2) ||
      !ReadBufferValue(rsiHandle, 1, rsi1) ||
      !ReadBufferValue(atrHandle, 1, atr1))
   {
      Print("Indicator data not ready; skipping bar.");
      return;
   }

   bool bullishCross = (fast2 <= slow2 && fast1 > slow1);
   bool bearishCross = (fast2 >= slow2 && fast1 < slow1);

   if(bullishCross && rsi1 >= InpBuyRSIMin)
      OpenPosition(ORDER_TYPE_BUY, atr1);
   else if(bearishCross && rsi1 <= InpSellRSIMax)
      OpenPosition(ORDER_TYPE_SELL, atr1);
}

//+------------------------------------------------------------------+
double NormalizeVolume(double volume)
{
   double minVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0.0 || minVol <= 0.0)
      return 0.0;

   volume = MathMin(volume, maxVol);
   volume = MathFloor(volume / step) * step;
   volume = NormalizeDouble(volume, 8);
   if(volume < minVol)
      return 0.0;
   return volume;
}

//+------------------------------------------------------------------+
double CalculateRiskVolume(ENUM_ORDER_TYPE orderType, double entry, double stop)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * (InpRiskPercent / 100.0);
   if(riskMoney <= 0.0)
      return 0.0;

   double oneLotPnl = 0.0;
   if(!OrderCalcProfit(orderType, _Symbol, 1.0, entry, stop, oneLotPnl))
   {
      Print("OrderCalcProfit failed: ", GetLastError());
      return 0.0;
   }
   double oneLotLoss = MathAbs(oneLotPnl);
   if(oneLotLoss <= 0.0)
      return 0.0;
   return NormalizeVolume(riskMoney / oneLotLoss);
}

//+------------------------------------------------------------------+
void OpenPosition(ENUM_ORDER_TYPE orderType, double atr)
{
   if(atr <= 0.0)
      return;
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick))
      return;

   double entry = (orderType == ORDER_TYPE_BUY) ? tick.ask : tick.bid;
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDistance = (double)stopsLevel * point;
   double slDistance = MathMax(2.0 * atr, minDistance + 2.0 * point);
   double tpDistance = MathMax(slDistance * InpRewardRisk, minDistance + 2.0 * point);

   double sl, tp;
   if(orderType == ORDER_TYPE_BUY)
   {
      sl = NormalizeDouble(entry - slDistance, _Digits);
      tp = NormalizeDouble(entry + tpDistance, _Digits);
   }
   else
   {
      sl = NormalizeDouble(entry + slDistance, _Digits);
      tp = NormalizeDouble(entry - tpDistance, _Digits);
   }

   double volume = CalculateRiskVolume(orderType, entry, sl);
   if(volume <= 0.0)
   {
      Print("Trade skipped: volume invalid or below broker minimum.");
      return;
   }

   bool sent = false;
   if(orderType == ORDER_TYPE_BUY)
      sent = trade.Buy(volume, _Symbol, 0.0, sl, tp, "Demo EMA RSI BUY");
   else
      sent = trade.Sell(volume, _Symbol, 0.0, sl, tp, "Demo EMA RSI SELL");

   if(!sent)
   {
      Print("Order failed: ", trade.ResultRetcode(), " ",
            trade.ResultRetcodeDescription());
      return;
   }

   Print("Order submitted. Volume=", DoubleToString(volume, 2),
         " SL=", DoubleToString(sl, _Digits),
         " TP=", DoubleToString(tp, _Digits),
         " retcode=", trade.ResultRetcode());
}
//+------------------------------------------------------------------+
