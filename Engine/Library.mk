# Reuse upstream format/codec and callback objects.
# This target has no executable entry point.
.PHONY: embedded
embedded: CXXFLAGS += -DZ7_APPKIT
embedded: $(O)/lib7zip.dylib
$(O)/lib7zip.dylib: $(filter-out $(O)/MainAr.o $(O)/Main.o $(O)/ArchiveCommandLine.o $(O)/CommandLineParser.o $(O)/PercentPrinter.o,$(OBJS)) $(O)/Native.o $(O)/Bridge.o $(O)/Lang.o
	$(CXX) $(MY_ARCH) -dynamiclib -install_name @rpath/lib7zip.dylib -Wl,-exported_symbol,_SevenZipPerform -Wl,-exported_symbol,_SevenZipPrepare -Wl,-exported_symbol,_SevenZipCancel -Wl,-exported_symbol,_SevenZipPause -Wl,-exported_symbol,_SevenZipStatus -Wl,-exported_symbol,_SevenZipLanguage -o $@ $^
$(O)/Bridge.o: Bridge.cpp | $(O)
	$(CXX) $(CXXFLAGS) $<
$(O)/Native.o: Native.cpp | $(O)
	$(CXX) $(CXXFLAGS) $<
