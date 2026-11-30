The bench
=========

.. cpp:namespace:: sctb

A test is a class derived from :cpp:class:`testbench`, and ``sctb/testbench.hpp`` is the one header it includes, after
the one of its model. The interfaces, the model and the checks are members of the test, made with the bench as their
first argument, and ``run()`` is the test.

.. code-block:: cpp

    #include "Vmy_shim.h"
    #include "sctb/testbench.hpp"

    class my_tb : public sctb::testbench<Vmy_shim> {
    public:
        my_tb(int argc, char *argv[]) : testbench(argc, argv) {
            scoreboard.watch(output);
        }

        void run() override {
            reset_dut();
            // ... the stimulus, and scoreboard.expect() for each input
            end_test(16);
        }

    private:
        const my_model model;
        sctb::axis_source<> input{*this, "in", 32};
        sctb::axis_sink<> output{*this, "out", 32};
        sctb::axis_master<> &master = input.get_master();
        sctb::scoreboard<sctb::axis_beat<>> scoreboard{*this, "my_device", model, &my_model::compare};
        const int64_t n_vectors = vectors(100000);
    };

    SCTB_MAIN(my_tb)

Bench (``bench``)
-----------------

.. cpp:class:: bench

   What every test has: the command line, the clock, the reset and the waveform, and the checks and the coverage that
   registered with it. It does not need the headers of Verilator, so the endpoints and the checks can take it.
   :cpp:func:`init` runs before any of its members is made.

   .. cpp:function:: bench(int argc, char *argv[], std::initializer_list<help_entry> arguments = {{"vectors", "how many vectors to send, the test has a default"}})

      ``arguments`` are the positional arguments of the test for the menu of ``--help``, see :cpp:class:`options`.

   .. cpp:function:: virtual void run() = 0

      The test, run as a thread once the simulation starts, so it can wait. It ends the simulation, usually with
      :cpp:func:`end_test`.

   .. cpp:member:: const options opts

      The command line.

   .. cpp:member:: clock clk

   .. cpp:member:: sc_signal<bool> reset

      Active low, in the waveform as ``reset``.

   .. cpp:member:: trace waveform

      The waveform, with the clock, the reset and the endpoints made with the bench already in it.

   .. cpp:member:: sc_time timeout

      How long the test may run before it counts as hung, none by default. A test that can hang sets it in its
      constructor.

   .. cpp:member:: covergroup coverage

      The coverpoints made with the bench, which :cpp:func:`end_test` reports.

   .. cpp:function:: int64_t vectors(int64_t default_vectors) const

      The first positional argument of the command line, or the default when there is none.

   .. cpp:function:: void reset_dut(int64_t cycles = 4, int64_t settle = 0)

      Holds the reset for ``cycles``, releases it, and waits ``settle`` more cycles. From ``run()``.

   .. cpp:function:: void stages(const std::vector<std::string> &names)

      Names the stages of the test for the waveform, from the constructor, see :cpp:func:`trace::define_stages`.

   .. cpp:function:: void stage(const std::string &name)

      Marks the start of a stage, see :cpp:func:`trace::stage`.

   .. cpp:function:: void wait_for_checks(int64_t max_cycles)

      Waits until no registered check waits for anything, up to ``max_cycles``. For a check that looks at the totals
      before the end, like :cpp:func:`check_latency`. From ``run()``.

   .. cpp:function:: void end_test(int64_t drain_cycles = 0)

      The end of a test, from ``run()``: waits for the registered checks for up to ``drain_cycles``, calls ``finish()``
      on each, reports the coverage when there is any and how many results each check looked at, and ends the
      simulation with :cpp:func:`finish`.

   .. cpp:function:: void add_checker(checker &check)

      Called by the checks made with the bench. A check of a kind of its own calls it too.

   .. cpp:function:: const sc_module &device() const

      The model of the device, which the endpoints connect to.

Testbench (``testbench``)
-------------------------

.. cpp:class:: template<typename Model> testbench : public bench

   The bench with the device. ``Model`` is the class Verilator made of the shim, which has to have the ports ``clock``
   and ``reset``. The command line goes to Verilator before the model is made.

   .. cpp:function:: testbench(int argc, char *argv[], std::initializer_list<help_entry> arguments = {{"vectors", "how many vectors to send, the test has a default"}})

      Makes the model, connects its clock and reset, and adds the signals inside it to the waveform, see
      :doc:`/architecture/waveforms`.

   .. cpp:member:: Model dut

   .. cpp:function:: int execute()

      Runs the test: ``run()`` as a thread, until it ends the simulation or the :cpp:member:`timeout` passes, then
      closes the model. Returns the exit code.

.. c:macro:: SCTB_MAIN(test_class)

   The ``sc_main`` of a test: makes an object of ``test_class``, whose constructor takes ``argc`` and ``argv``, and
   returns what :cpp:func:`testbench::execute` returns.

Numbered endpoints (``array``)
------------------------------

.. cpp:class:: template<typename T> array

   A number of objects of the same kind, for the ports of a device that come in numbered groups. They are kept in a
   ``std::deque``, which never moves what it holds, as the objects of SystemC can not be moved.

   .. cpp:function:: template<typename... Args> array(bench &tb, const std::string &prefix, size_t count, const Args &... args)

      ``count`` objects, each made with the bench, the name ``<prefix>0``, ``<prefix>1`` and so on, and the same other
      arguments.

      .. code-block:: cpp

          sctb::array<sctb::axil_responder> slaves{*this, "axil_out", 8};

   .. cpp:function:: array()

      Empty, for objects whose arguments differ from one to the other.

   .. cpp:function:: template<typename... Args> T &emplace(Args &&... args)

      Makes one more object at the end with these arguments, for example in the constructor of the test.

   .. cpp:function:: T &operator[](size_t index)

   .. cpp:function:: size_t size() const

   ``begin()`` and ``end()`` make it a range.
