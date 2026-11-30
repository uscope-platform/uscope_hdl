Checking
========

.. cpp:namespace:: sctb

Checks made with the bench (``checker``)
----------------------------------------

.. cpp:class:: checker

   What the bench needs of a check to end a test. A scoreboard, an unordered board, or a check of a kind of its own
   derives from it and registers with :cpp:func:`bench::add_checker`, so :cpp:func:`bench::end_test` drains and
   finishes it without the test listing it. A registered check can not be copied or moved, as the bench keeps its
   address.

   .. cpp:function:: virtual const std::string &get_name() const = 0
   .. cpp:function:: virtual size_t get_pending() const = 0

      What was expected and has not come yet.

   .. cpp:function:: virtual int64_t get_checked() const = 0
   .. cpp:function:: virtual void finish() = 0

      The test is over: what is still pending never came, which is an error.

Scoreboard (``scoreboard``)
---------------------------

.. cpp:class:: template<typename beat_type> scoreboard

   Checks that what comes out of a device is what the reference model said would come out. The beats are matched
   in order. The latency is measured on the way, from the time a beat is expected (when its input went in) to the
   time it is observed (when it came out), so a test measures the depth of the pipeline without knowing it in
   advance.

   ``beat_type`` is whatever the test compares, the scoreboard only stores it and hands it to the comparison. It is
   not tied to any protocol: the transfer of a stream, ``axis_beat<>`` or the one the endpoints of the test use, for
   example ``axis_beat<uint32_t>`` (see :cpp:struct:`axis_beat`), is one choice, and a transaction of another bus or a
   packet is as good. The scoreboard and the checks that take it are templates defined in the headers, so a new type
   needs nothing built for it.

   .. cpp:type:: compare_function = std::function<std::string(const beat_type &expected, const beat_type &actual, uint64_t tag)>

      Returns an empty string when the beats match, otherwise what differs. The string is built on a mismatch.
      The third argument is the tag given to :cpp:func:`expect`, which the scoreboard carries through and never
      looks at.

   .. cpp:type:: compare_function_without_tag = std::function<std::string(const beat_type &expected, const beat_type &actual)>

      The comparison of a test that has nothing to say about the input: it is not given the tag. The expected beat
      says everything, which is the case of a device that passes its input through, like the fifo.

   .. cpp:function:: template<typename... compare_type> scoreboard(bench &tb, const std::string &name, compare_type &&... compare)

      The clock period, for the latency, is the one of the bench, and the scoreboard registers with it. The comparison
      is one of:

      * a :cpp:type:`compare_function` or a :cpp:type:`compare_function_without_tag`
      * an object and a member function of it, ``const``, that takes the two beats and the tag, or only the two beats

      .. code-block:: cpp

          sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "fp32_to_fp64", model, &fp32_to_fp64_model::compare};

   .. cpp:function:: template<typename source_type> scoreboard &watch(source_type &source)

      Hands the scoreboard every beat that ``source`` receives, for example an :cpp:class:`axis_sink`, so a test writes
      ``scoreboard.watch(output)`` in its constructor.

   .. cpp:function:: void expect(const beat_type &beat, uint64_t tag = 0)

      The reference model says this will come out. The tag is opaque to the scoreboard: it stores it with the beat
      and gives it back to the comparison unchanged. It is whatever the test needs to report, for example the input
      that produced the beat, or an index into the test's own data. A comparison that takes only the two beats is
      not given it.

   .. cpp:function:: void observe(const beat_type &beat)

      This came out. It is compared with the oldest beat that is expected and reported if it differs. A beat that
      comes out when none is expected is an error.

   .. cpp:function:: void finish()

      To be called when the test is over: what is still waiting never came out, and that is an error.

   .. cpp:function:: size_t get_pending() const

      Beats that are expected and have not come out yet.

   .. cpp:function:: int64_t get_checked() const

   .. cpp:function:: int64_t get_min_latency() const
   .. cpp:function:: int64_t get_max_latency() const

      In clock cycles. Valid once a result has been checked.

Results in any order (``unordered_board``)
------------------------------------------

.. cpp:class:: template<typename beat_type> unordered_board : public checker

   Checks that what comes out is what was expected, in any order: every expected beat has to come exactly once. For a
   place where the order is a choice of the device, like the order an arbiter lets its masters through. It does not
   measure the latency.

   .. cpp:type:: compare_function = std::function<std::string(const beat_type &expected, const beat_type &actual)>

      Empty when the two beats are the same one. A beat that comes out is matched with the first expected beat it
      is the same as.

   .. cpp:function:: unordered_board(bench &tb, const std::string &name, compare_function compare)
   .. cpp:function:: template<typename T> unordered_board(bench &tb, const std::string &name, const T &object, std::string (T::*method)(const beat_type &, const beat_type &) const)

      The board registers with the bench.

   .. cpp:function:: void expect(const beat_type &beat)
   .. cpp:function:: void observe(const beat_type &beat)

      A beat that no expected one matches, or that came twice, is an error.

The checks of an interface (``bus_boards``)
-------------------------------------------

.. cpp:class:: template<typename write_board_type, typename read_board_type, typename monitor_type> bus_boards

   A monitor on a memory mapped interface, and a board of its writes and one of its reads that the monitor hands what
   it sees. Both boards are registered with the bench, as ``<name>_writes`` and ``<name>_reads``.

   .. cpp:function:: template<typename model_type, typename write_compare_type, typename read_compare_type, typename endpoint_type> bus_boards(bench &tb, const std::string &name, const model_type &model, write_compare_type compare_write, read_compare_type compare_read, endpoint_type &watched)

      The comparisons are member functions of the model, given to the boards as to a scoreboard. ``watched`` is the
      driver or the responder of the interface.

      .. code-block:: cpp

          sctb::axil_boards master_boards{*this, "master", model, &axil_crossbar_model::compare,
                                          &axil_crossbar_model::compare_read, upstream};

   .. cpp:member:: write_board_type writes
   .. cpp:member:: read_board_type reads

      What the test tells what to expect, ``boards.writes.expect(...)``.

   .. cpp:function:: void only_when(std::function<bool()> condition)

      The transactions are only handed to the boards while the condition holds, for a part of a test where what
      reaches the interface can not be expected.

.. cpp:type:: axil_boards = bus_boards<scoreboard<axil_write>, scoreboard<axil_read>, axil_monitor>
.. cpp:type:: axi_boards = bus_boards<scoreboard<axi_write>, scoreboard<axi_read>, axi_monitor>

   The transactions of the interface in the order they happen.

.. cpp:type:: axil_unordered_boards = bus_boards<unordered_board<axil_write>, unordered_board<axil_read>, axil_monitor>
.. cpp:type:: axi_unordered_boards = bus_boards<unordered_board<axi_write>, unordered_board<axi_read>, axi_monitor>

   The transactions of the interface in any order.

End of test checks (``checks``)
-------------------------------

Each one reports to the reporter and can be used on its own. A test picks the ones that make sense for its device,
after :cpp:func:`bench::wait_for_checks` has let the device empty and before :cpp:func:`bench::end_test`. They are
templates on the beat of the scoreboard they are given, so they work whichever beat the scoreboard holds.

.. cpp:function:: template<typename beat_type> void drain(const scoreboard<beat_type> &board, const clock &clk, int64_t max_cycles)

   Waits for what is still in one scoreboard to come out, up to ``max_cycles``. Call it from a thread.
   :cpp:func:`bench::wait_for_checks` does the same for every check of the bench.

.. cpp:function:: template<typename beat_type> void check_latency(const scoreboard<beat_type> &board, int64_t cycles)

   Every result has to take the same number of cycles, and it has to be ``cycles``. Nothing coming out at all is
   an error too.

.. cpp:function:: void check_throughput(int64_t beats, sc_time elapsed, const clock &clk)

   A device that takes a beat every cycle takes ``beats`` cycles for ``beats`` beats, give or take the cycle the
   sequence starts in. More than that means the input stalled.

Coverage (``coverage``)
-----------------------

.. cpp:class:: coverpoint

   Functional coverage of a value that falls in one of a list of named bins. The classification is up to the test,
   which tells the coverpoint which bin it was.

   .. cpp:function:: coverpoint(bench &tb, const std::string &name, const std::vector<std::string> &bin_names)

      The coverpoint goes in the :cpp:member:`bench::coverage` of the bench, which :cpp:func:`bench::end_test`
      reports. It can not be copied, the covergroup keeps its address.

   .. cpp:function:: void hit(size_t bin)

   .. cpp:function:: bool report() const

      Prints how many times each bin was hit, returns whether all of them were.

.. cpp:class:: covergroup

   A set of coverpoints. A bin that was never hit means the test did not look at that case, so it is reported as an
   error. The bench has one, and the coverpoints made with the bench are in it.

   .. cpp:function:: void add(const coverpoint &point)

   .. cpp:function:: bool report() const

      Reports every coverpoint, and an error if any bin was never hit. Returns whether all of them were.
