`timescale 1ns/1ps
module tb_tx_partial_wstrb;
  reg aclk=0, pclk=0, aresetn=0, presetn=0;
  always #5 aclk=~aclk; always #7 pclk=~pclk;
  reg [7:0] awaddr=0, araddr=0; reg awvalid=0,wvalid=0,bready=0,arvalid=0,rready=0;
  reg [31:0] wdata=0; reg [3:0] wstrb=0;
  wire awready,wready,arready,bvalid,rvalid; wire [1:0] bresp,rresp; wire [31:0] rdata;
  wire tx_valid,rx_ready,irq; reg tx_ready=0,rx_valid=0; reg [31:0] rx_data=0; wire [31:0] tx_data;
  axi4lite_async_fifo_top dut(.aclk(aclk),.aresetn(aresetn),.pclk(pclk),.presetn(presetn),
    .s_axi_awaddr(awaddr),.s_axi_awvalid(awvalid),.s_axi_awready(awready),.s_axi_wdata(wdata),.s_axi_wstrb(wstrb),
    .s_axi_wvalid(wvalid),.s_axi_wready(wready),.s_axi_bresp(bresp),.s_axi_bvalid(bvalid),.s_axi_bready(bready),
    .s_axi_araddr(araddr),.s_axi_arvalid(arvalid),.s_axi_arready(arready),.s_axi_rdata(rdata),.s_axi_rresp(rresp),
    .s_axi_rvalid(rvalid),.s_axi_rready(rready),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_data(tx_data),
    .rx_valid(rx_valid),.rx_ready(rx_ready),.rx_data(rx_data),.irq(irq));
  task automatic axi_write(input [7:0] addr,input [31:0] data,input [3:0] strb,output [1:0] resp);
    begin
      @(negedge aclk); awaddr=addr; wdata=data; wstrb=strb; awvalid=1; wvalid=1; bready=0;
      do @(posedge aclk); while (!(awready && wready));
      @(negedge aclk); awvalid=0; wvalid=0;
      wait(bvalid); resp=bresp; @(negedge aclk); bready=1; @(posedge aclk); @(negedge aclk); bready=0;
    end
  endtask
  task automatic axi_read(input [7:0] addr,output [31:0] data,output [1:0] resp);
    begin
      @(negedge aclk); araddr=addr; arvalid=1; rready=0;
      do @(posedge aclk); while (!arready);
      @(negedge aclk); arvalid=0; wait(rvalid); data=rdata; resp=rresp;
      @(negedge aclk); rready=1; @(posedge aclk); @(negedge aclk); rready=0;
    end
  endtask
  initial begin
    reg [1:0] resp; reg [31:0] rd; reg [3:0] masks[0:4]; integer i;
    masks[0]=4'b0001; masks[1]=4'b0011; masks[2]=4'b1100; masks[3]=4'b1110; masks[4]=4'b0000;
    repeat(5) @(posedge aclk); aresetn=1; presetn=1; repeat(5) @(posedge aclk);
    for(i=0;i<5;i=i+1) begin
      axi_write(8'h14,32'hCAFE_BABE,masks[i],resp);
      if(resp!==2'b10) $fatal(1,"WSTRB=%b expected SLVERR, got %b",masks[i],resp);
      axi_read(8'h08,rd,resp);
      if(resp!==2'b00 || rd[4:0]!==5'd0) $fatal(1,"WSTRB=%b caused TX FIFO push; level=%h",masks[i],rd);
      axi_read(8'h04,rd,resp);
      if(rd[4]!==1'b0) $fatal(1,"WSTRB=%b incorrectly set tx_overflow",masks[i]);
    end
    axi_write(8'h14,32'h1234_5678,4'b1111,resp);
    if(resp!==2'b00) $fatal(1,"Full-word TX_DATA write should return OKAY");
    axi_read(8'h08,rd,resp);
    if(rd[4:0]!==5'd1) $fatal(1,"Full-word write failed to push one word, level=%h",rd);
    $display("PASS: partial TX_DATA writes SLVERR/no push/no overflow; full-word write pushes"); $finish;
  end
endmodule
