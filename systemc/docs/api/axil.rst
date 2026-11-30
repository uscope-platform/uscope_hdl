AXI-Lite
========

.. cpp:namespace:: sctb

``axil``. The AXI4-Lite interface, the counterpart of the ``axi_lite`` interface and of ``axi_lite_BFM`` in ``Common``.
It has the same five channels as :doc:`axi` (``aw``, ``w``, ``b``, ``ar``, ``r``) but every transaction is a single
beat of the full width of the bus, and there are no ids, bursts or ``last``. A test includes ``sctb/axil.hpp``, or the
parts from ``sctb/axil/``. The response is the ``axi_response`` of the full interface.

Bus
---

.. cpp:class:: axil_bus

   The 19 signals of the interface, under the names ``<name>_awvalid``, ``<name>_wdata`` and so on.

   .. cpp:function:: explicit axil_bus(const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32)

      The data is 32 or 64 bits, the address from 1 to 64.

.. cpp:function:: void connect_axil(axil_bus &bus, const sc_module &model, const std::string &interface_name)

   Binds the ports ``<name>_awaddr``, ``<name>_awprot``, ``<name>_awvalid``, ``<name>_awready``, ``<name>_wdata``,
   ``<name>_wstrb``, ``<name>_wvalid``, ``<name>_wready``, ``<name>_bresp``, ``<name>_bvalid``, ``<name>_bready``, the
   same for ``ar`` and ``r`` (``rdata``, ``rresp``), of the model. All 19 have to exist.

Master and slave
----------------

.. cpp:class:: axil_master

   Drives an interface of a device that is a slave. The calls block until the transaction is over, so they are made from
   a thread. One transaction is in flight per direction.

   .. cpp:function:: axi_response write(uint64_t address, uint64_t data, uint64_t strobe = ~0)
   .. cpp:function:: axi_response read(uint64_t address, uint64_t &data)
   .. cpp:function:: void set_prot(uint32_t prot)
   .. cpp:function:: void idle(int64_t cycles = 1)

.. cpp:class:: axil_slave

   Answers an interface that the device drives, with a sparse memory that starts as zeros. The address and the data of a
   write are taken in either order.

   .. cpp:function:: void set_hung(bool hung)
   .. cpp:function:: void set_latency(uint32_t cycles)
   .. cpp:function:: void set_response(axi_response response)
   .. cpp:function:: void add_write_listener(std::function<void(const axil_write &)> listener)
   .. cpp:function:: void add_read_listener(std::function<void(const axil_read &)> listener)
   .. cpp:function:: uint64_t peek(uint64_t address) const
   .. cpp:function:: void poke(uint64_t address, uint64_t data)

.. cpp:class:: axil_driver

   The bus and a master. ``get_bus()`` and ``get_master()``.

   .. cpp:function:: axil_driver(bench &tb, const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32)

      Connects the ports of the device called ``<name>_awvalid`` and so on, see :cpp:func:`connect_axil`, and adds the
      interface to the waveform.

.. cpp:class:: axil_responder

   The bus and a slave. ``get_bus()`` and ``get_slave()``.

   .. cpp:function:: axil_responder(bench &tb, const std::string &name, uint32_t data_bits = 32, uint32_t addr_bits = 32)

:cpp:type:`axil_boards` and :cpp:type:`axil_unordered_boards` put a monitor and the boards of writes and reads on a
driver or a responder, see :doc:`checking`.

Monitor and transactions
------------------------

.. cpp:struct:: axil_write

   ``address``, ``data``, ``strobe`` and ``response``.

.. cpp:struct:: axil_read

   ``address``, ``data`` and ``response``.

.. cpp:function:: std::string compare(const axil_write &expected, const axil_write &actual)
.. cpp:function:: std::string compare(const axil_read &expected, const axil_read &actual)

   What differs, empty when they are the same, for the comparison of a scoreboard.

.. cpp:class:: axil_monitor

   Watches an interface and hands whole transactions to its listeners: a write when its response is taken, a read when
   its data is taken. A response nobody asked for is an error.

   .. cpp:function:: axil_monitor(const std::string &name, axil_bus &bus, const clock &clk)
   .. cpp:function:: void add_write_listener(std::function<void(const axil_write &)> listener)
   .. cpp:function:: void add_read_listener(std::function<void(const axil_read &)> listener)

Tracing
-------

``trace::add`` takes an ``axil_bus``, an ``axil_driver`` or an ``axil_responder``. A driver or a responder made with
the bench is added by itself.
